use std::{
    io::{Read, Write},
    os::unix::fs::FileExt,
    process::{Command, Stdio},
    time::Instant,
};
use wgpu::*;

const SIZE: Extent3d = Extent3d {
    width: 1920,
    height: 1080,
    depth_or_array_layers: 1,
};
const BYTES: u64 = 1920 * 1080 * 4;

struct Renderer {
    device: Device,
    queue: Queue,
    texture: Texture,
    positions: Buffer,
    staging: Buffer,
    pipelines: [(RenderPipeline, BindGroup); 2],
}

impl Renderer {
    async fn new(count: u32) -> Self {
        let instance = Instance::new(&InstanceDescriptor {
            backends: Backends::VULKAN,
            ..Default::default()
        });
        let adapter = instance.request_adapter(&Default::default()).await.unwrap();
        eprintln!("wgpu: {}", adapter.get_info().name);
        let (device, queue) = adapter.request_device(&Default::default()).await.unwrap();
        let format = TextureFormat::Rgba8Unorm;
        let texture = device.create_texture(&TextureDescriptor {
            label: None,
            size: SIZE,
            mip_level_count: 1,
            sample_count: 1,
            dimension: TextureDimension::D2,
            format,
            usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let positions = device.create_buffer(&BufferDescriptor {
            label: None,
            size: count as u64 * 8,
            usage: BufferUsages::STORAGE | BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let staging = device.create_buffer(&BufferDescriptor {
            label: None,
            size: BYTES,
            usage: BufferUsages::MAP_READ | BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let shader = device.create_shader_module(include_wgsl!("graph.wgsl"));
        let pipelines = [
            ("edges", "gray", PrimitiveTopology::LineList),
            ("nodes", "white", PrimitiveTopology::TriangleList),
        ]
        .map(|(vertex, fragment, topology)| {
            let pipeline = device.create_render_pipeline(&RenderPipelineDescriptor {
                label: None,
                layout: None,
                vertex: VertexState {
                    module: &shader,
                    entry_point: Some(vertex),
                    buffers: &[],
                    compilation_options: Default::default(),
                },
                fragment: Some(FragmentState {
                    module: &shader,
                    entry_point: Some(fragment),
                    targets: &[Some(format.into())],
                    compilation_options: Default::default(),
                }),
                primitive: PrimitiveState {
                    topology,
                    ..Default::default()
                },
                depth_stencil: None,
                multisample: Default::default(),
                multiview: None,
                cache: None,
            });
            let group = device.create_bind_group(&BindGroupDescriptor {
                label: None,
                layout: &pipeline.get_bind_group_layout(0),
                entries: &[BindGroupEntry {
                    binding: 0,
                    resource: positions.as_entire_binding(),
                }],
            });
            (pipeline, group)
        });
        Self {
            device,
            queue,
            texture,
            positions,
            staging,
            pipelines,
        }
    }

    fn draw(&self, points: &[[f32; 2]], output: Option<&std::fs::File>) {
        self.queue
            .write_buffer(&self.positions, 0, bytemuck::cast_slice(points));
        let mut encoder = self.device.create_command_encoder(&Default::default());
        let view = self.texture.create_view(&Default::default());
        {
            let mut pass = encoder.begin_render_pass(&RenderPassDescriptor {
                color_attachments: &[Some(RenderPassColorAttachment {
                    view: &view,
                    resolve_target: None,
                    depth_slice: None,
                    ops: Operations {
                        load: LoadOp::Clear(Color::BLACK),
                        store: StoreOp::Store,
                    },
                })],
                ..Default::default()
            });
            for (pipeline, group) in &self.pipelines {
                pass.set_pipeline(pipeline);
                pass.set_bind_group(0, group, &[]);
                pass.draw(0..6, 0..points.len() as u32);
            }
        }
        if output.is_some() {
            encoder.copy_texture_to_buffer(
                self.texture.as_image_copy(),
                TexelCopyBufferInfo {
                    buffer: &self.staging,
                    layout: TexelCopyBufferLayout {
                        offset: 0,
                        bytes_per_row: Some(SIZE.width * 4),
                        rows_per_image: None,
                    },
                },
                SIZE,
            );
        }
        self.queue.submit([encoder.finish()]);
        if let Some(file) = output {
            let slice = self.staging.slice(..);
            slice.map_async(MapMode::Read, |r| r.unwrap());
            self.device.poll(PollType::Wait).unwrap();
            file.write_all_at(&slice.get_mapped_range(), 0).unwrap();
            self.staging.unmap();
        } else {
            self.device.poll(PollType::Wait).unwrap();
        }
    }
}

fn run(count: u32, mode: &str, gpu: &Renderer) {
    let file = tempfile::NamedTempFile::new_in("/dev/shm").unwrap();
    file.as_file()
        .set_len(if mode == "pixels" {
            BYTES
        } else {
            count as u64 * 8
        })
        .unwrap();
    let mut host = (mode != "gpu-only").then(|| {
        Command::new("./target/host")
            .arg(count.to_string())
            .arg(mode)
            .arg(file.path())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap()
    });
    let mut points = vec![[0f32; 2]; count as usize];
    let mut times = Vec::new();
    for frame in 0..140 {
        for (i, p) in points.iter_mut().enumerate() {
            let angle = i as f32 * 0.12 + frame as f32 * 0.001;
            let r = 0.94 * ((i + 1) as f32 / count as f32).sqrt();
            *p = [960. * (1. + r * angle.cos()), 540. * (1. + r * angle.sin())];
        }
        let start = Instant::now();
        match mode {
            "positions" => file
                .as_file()
                .write_all_at(bytemuck::cast_slice(&points), 0)
                .unwrap(),
            "pixels" => gpu.draw(&points, Some(file.as_file())),
            _ => gpu.draw(&points, None),
        }
        if let Some(child) = &mut host {
            child.stdin.as_mut().unwrap().write_all(b"x").unwrap();
            child.stdout.as_mut().unwrap().read_exact(&mut [0]).unwrap();
        }
        if frame >= 20 {
            times.push(start.elapsed().as_secs_f64() * 1000.);
        }
    }
    if let Some(mut child) = host {
        assert!(child.wait().unwrap().success());
    }
    times.sort_by(f64::total_cmp);
    println!("{count},{mode},{:.3},{:.3}", times[59], times[113]);
}

fn main() {
    println!("nodes,mode,p50_ms,p95_ms");
    for count in [1000, 10000] {
        let gpu = pollster::block_on(Renderer::new(count));
        for mode in ["positions", "gpu-only", "pixels"] {
            run(count, mode, &gpu);
        }
    }
}
