//! Deterministic local modularity moves on the undirected graph. A reverse
//! link adds another unit of weight. Only the community color mode needs this.
use crate::Graph;

pub(super) fn communities(graph: &Graph) -> Vec<Option<usize>> {
    let n = graph.notes.len();
    let mut neighbors = vec![Vec::new(); n];
    for &(a, b) in &graph.links {
        neighbors[a].push(b);
        neighbors[b].push(a);
    }
    let mut labels: Vec<_> = (0..n).collect();
    let mut volume: Vec<_> = neighbors.iter().map(Vec::len).collect();
    let mut order = labels.clone();
    order.sort_by_key(|&i| (volume[i], i));
    let mut weights = vec![0usize; n];
    let mut candidates = Vec::new();
    let total = 2 * graph.links.len() as i128;
    // Bound the work on very large vaults. Each sweep visits each edge twice.
    for _ in 0..12 {
        let mut changed = false;
        for &i in &order {
            let degree = neighbors[i].len();
            if degree == 0 {
                continue;
            }
            let old = labels[i];
            volume[old] -= degree;
            for &j in &neighbors[i] {
                let label = labels[j];
                if weights[label] == 0 {
                    candidates.push(label);
                }
                weights[label] += 1;
            }
            let score = |label: usize| {
                total * weights[label] as i128 - degree as i128 * volume[label] as i128
            };
            let mut best = old;
            for &label in &candidates {
                if score(label) > score(best) {
                    best = label;
                }
            }
            for label in candidates.drain(..) {
                weights[label] = 0;
            }
            labels[i] = best;
            volume[best] += degree;
            changed |= best != old;
        }
        if !changed {
            break;
        }
    }
    // Use the most connected note to identify a group, independent of the
    // transient label chosen by the optimizer and the sorted file indices.
    let mut hubs = vec![None; n];
    for &i in &order {
        if !neighbors[i].is_empty() {
            hubs[labels[i]] = Some(i);
        }
    }
    labels.into_iter().map(|label| hubs[label]).collect()
}
