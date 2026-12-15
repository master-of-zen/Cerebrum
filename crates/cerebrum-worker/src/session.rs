//! Volatile layout memory. No state files, vault writes or external service.
//! A view may seed itself from another live view once, at startup. Subsequent
//! changes use only its own memory, including an undo of a recent vault edit.
use cerebrum_core::{
    Graph,
    scene::{Layout, Scene},
};
use std::{
    collections::VecDeque,
    path::Path,
    sync::{Arc, Mutex},
};

pub type Key = blake3::Hash;
type History = VecDeque<(Key, Arc<Layout>)>;

pub fn key(graph: &Graph) -> Key {
    // Positions are in sorted note order. Match both paths and directed edges,
    // even when a replacement graph has exactly the same number of notes.
    let mut hash = blake3::Hasher::new();
    hash.update(&(graph.notes.len() as u64).to_le_bytes());
    for name in &graph.notes {
        hash.update(&(name.len() as u64).to_le_bytes());
        hash.update(name.as_bytes());
    }
    for &(a, b) in &graph.links {
        hash.update(&(a as u64).to_le_bytes());
        hash.update(&(b as u64).to_le_bytes());
    }
    hash.finalize()
}

#[derive(Clone, Default)]
pub struct Memory {
    layouts: Arc<Mutex<History>>,
}

impl Memory {
    pub fn join(&self, root: &Path, id: Key, count: usize) -> Option<Layout> {
        #[cfg(target_os = "linux")]
        {
            linux::join(root, id, count, self.clone()).ok().flatten()
        }
        #[cfg(not(target_os = "linux"))]
        {
            let _ = (root, id, count);
            None
        }
    }

    pub fn snapshot(&self, id: Key, scene: &Scene) {
        let mut entries = self.layouts.lock().unwrap();
        // A running Galaxy updates the handoff pose every frame. Reuse its
        // buffer unless a peer or the background loader still holds it.
        if let Some((key, layout)) = entries.front_mut()
            && *key == id
            && let Some(current) = Arc::get_mut(layout)
        {
            scene.copy_layout(current);
            return;
        }
        Self::remember(&mut entries, id, scene.layout());
    }

    fn remember(entries: &mut History, id: Key, layout: Layout) {
        entries.retain(|(k, _)| *k != id);
        entries.push_front((id, Arc::new(layout)));
        // Keep just a few poses for undo. Bound additional memory on big vaults.
        let mut bytes = 0;
        let keep = entries
            .iter()
            .take(4)
            .take_while(|(_, layout)| {
                bytes += std::mem::size_of_val(layout.anchors.as_slice());
                bytes <= 2 * 1024 * 1024
            })
            .count();
        entries.truncate(keep.max(1));
    }

    pub fn recall(&self, id: Key) -> Option<Arc<Layout>> {
        self.layouts
            .lock()
            .unwrap()
            .iter()
            .find(|(k, _)| *k == id)
            .map(|(_, layout)| layout.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_match_paths_and_directed_edges() {
        let mut graph = Graph {
            notes: vec!["one/A.md".to_owned(), "B.md".to_owned()],
            links: vec![(0, 1)],
            ..Graph::default()
        };
        let original = key(&graph);
        graph.notes[0] = "two/A.md".to_owned();
        assert_ne!(key(&graph), original);
        graph.notes[0] = "one/A.md".to_owned();
        graph.links[0] = (1, 0);
        assert_ne!(key(&graph), original);
        graph.links[0] = (0, 1);
        assert_eq!(key(&graph), original);
    }

    #[test]
    fn memory_replaces_a_pose_and_evicts_old_graphs_within_budget() {
        let memory = Memory::default();
        let remember =
            |id, layout| Memory::remember(&mut memory.layouts.lock().unwrap(), id, layout);
        let pose = |n| Layout {
            anchors: vec![[0., 1.]; n],
            forces: Default::default(),
        };
        let id = |i| blake3::hash(&[i]);
        for i in 0..4 {
            remember(id(i), pose(1));
        }
        remember(id(0), pose(2));
        remember(id(4), pose(3));
        assert_eq!(memory.recall(id(0)).unwrap().anchors.len(), 2);
        assert!(memory.recall(id(1)).is_none());
        assert!(memory.recall(id(2)).is_some());
        remember(id(5), pose(262145));
        assert!(memory.recall(id(4)).is_none());
        assert!(memory.recall(id(5)).is_some());
        remember(id(6), pose(0));
        assert!(memory.recall(id(5)).is_none());
        assert!(memory.recall(id(6)).is_some());
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use super::*;
    use cerebrum_core::forces::Forces;
    use rustix::{net, process};
    use std::{
        io::{self, Read, Write},
        os::linux::net::SocketAddrExt,
        os::unix::net::{SocketAddr, UnixListener, UnixStream},
        thread,
        time::{Duration, Instant},
    };

    const TIMEOUT: Duration = Duration::from_millis(180);

    // Abstract local sockets vanish with the process. Authenticate both ends
    // because this namespace has no filesystem permissions.
    fn check_peer(stream: &UnixStream) -> io::Result<()> {
        if net::sockopt::socket_peercred(stream)?.uid != process::geteuid() {
            return Err(io::ErrorKind::PermissionDenied.into());
        }
        stream.set_read_timeout(Some(TIMEOUT))?;
        stream.set_write_timeout(Some(TIMEOUT))
    }

    fn offer(memory: &Memory, mut stream: UnixStream) -> io::Result<()> {
        check_peer(&stream)?;
        let mut id = [0; 32];
        stream.read_exact(&mut id)?;
        // Only share the current layout. The private undo history stays local.
        let Some(layout) = memory
            .layouts
            .lock()
            .unwrap()
            .front()
            .filter(|(k, _)| k.as_bytes() == &id)
            .map(|(_, l)| l.clone())
        else {
            return Ok(());
        };
        let f = layout.forces;
        let mut bytes = Vec::with_capacity(8 + 8 * layout.anchors.len());
        for value in [f.center, f.repel, f.link, f.distance] {
            bytes.extend_from_slice(&value.to_le_bytes());
        }
        for value in layout.anchors.iter().flatten() {
            bytes.extend_from_slice(&value.to_le_bytes());
        }
        stream.write_all(&bytes)
    }

    fn request(name: &[u8], id: Key, n: usize) -> io::Result<Layout> {
        let socket = net::socket_with(
            net::AddressFamily::UNIX,
            net::SocketType::STREAM,
            net::SocketFlags::NONBLOCK | net::SocketFlags::CLOEXEC,
            None,
        )?;
        net::connect(&socket, &net::SocketAddrUnix::new_abstract_name(name)?)?;
        let mut stream = UnixStream::from(socket);
        stream.set_nonblocking(false)?;
        check_peer(&stream)?;
        stream.write_all(id.as_bytes())?;
        // Never use a length supplied by another process as an allocation size.
        let mut bytes = vec![0; 8 + 8 * n];
        stream.read_exact(&mut bytes)?;
        let force = |i: usize| u16::from_le_bytes([bytes[i], bytes[i + 1]]);
        let layout = Layout {
            forces: Forces {
                center: force(0),
                repel: force(2),
                link: force(4),
                distance: force(6),
            },
            anchors: bytes[8..]
                .as_chunks::<8>()
                .0
                .iter()
                .map(|b| {
                    [
                        f32::from_le_bytes(b[..4].try_into().unwrap()),
                        f32::from_le_bytes(b[4..].try_into().unwrap()),
                    ]
                })
                .collect(),
        };
        if !layout.valid_for(n) {
            return Err(io::ErrorKind::InvalidData.into());
        }
        Ok(layout)
    }

    pub(super) fn join(
        root: &Path,
        id: Key,
        count: usize,
        memory: Memory,
    ) -> io::Result<Option<Layout>> {
        let path = root.canonicalize()?;
        let mut namespace = blake3::Hasher::new();
        namespace.update(&process::geteuid().as_raw().to_le_bytes());
        namespace.update(path.as_os_str().as_encoded_bytes());
        let base = format!("cerebrum.layout.v1.{}", namespace.finalize().to_hex());
        let mut initial = None;
        let mut bound = None;
        let deadline = Instant::now() + TIMEOUT;
        // Each live worker owns its own address. Opening or closing one needs
        // no election, polling, persistent broker, or lifetime beyond the view.
        for slot in 0..16 {
            let name = format!("{base}.{slot}");
            if bound.is_none() {
                let addr = SocketAddr::from_abstract_name(name.as_bytes())?;
                if let Ok(listener) = UnixListener::bind_addr(&addr) {
                    bound = Some(listener);
                    if initial.is_some() {
                        break;
                    }
                    continue;
                }
            }
            if initial.is_none() && Instant::now() < deadline {
                initial = request(name.as_bytes(), id, count).ok();
            }
            if initial.is_some() && bound.is_some() {
                break;
            }
        }
        if let Some(listener) = bound {
            thread::Builder::new()
                .name("cerebrum-layout".into())
                .spawn(move || {
                    for stream in listener.incoming() {
                        match stream {
                            Ok(stream) => {
                                let _ = offer(&memory, stream);
                            }
                            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                            Err(_) => break,
                        }
                    }
                })?;
        }
        Ok(initial)
    }
}
