// The 2D graph needs no textures or per-note items. Links and discs share
// one shader and a vertex buffer, with links emitted behind the notes.
namespace {
class GraphShader final : public QSGMaterialShader {
public:
  explicit GraphShader(bool stars) {
    const QDir dir(nativeDir());
    setShaderFileName(VertexStage, dir.filePath("graph.vert.qsb"));
    setShaderFileName(FragmentStage, dir.filePath(stars ? "stars.frag.qsb"
                                                        : "graph.frag.qsb"));
  }
  bool updateUniformData(RenderState &state, QSGMaterial *,
                         QSGMaterial *) override {
    auto *buffer = state.uniformData();
    if (state.isMatrixDirty())
      memcpy(buffer->data(), state.combinedMatrix().constData(), 64);
    if (state.isOpacityDirty()) {
      float opacity = state.opacity();
      memcpy(buffer->data() + 64, &opacity, sizeof(float));
    }
    return state.isMatrixDirty() || state.isOpacityDirty();
  }
};

class GraphMaterial final : public QSGMaterial {
  bool stars;

public:
  explicit GraphMaterial(bool stars) : stars(stars) {
    setFlag(Blending);
    setFlag(NoBatching);
  }
  QSGMaterialType *type() const override {
    static QSGMaterialType flat, space;
    return stars ? &space : &flat;
  }
  QSGMaterialShader *
  createShader(QSGRendererInterface::RenderMode) const override {
    return new GraphShader(stars);
  }
};

struct GraphVertex {
  float x, y, u, v, radius, bloom;
  unsigned char red, green, blue, alpha;
};

class GraphBatch final : public QSGGeometryNode {
public:
  explicit GraphBatch(bool stars = false) {
    using G = QSGGeometry;
    static const G::Attribute attrs[] = {
        G::Attribute::create(0, 2, G::FloatType, true),
        G::Attribute::create(1, 4, G::FloatType),
        G::Attribute::createWithAttributeType(2, 4, G::UnsignedByteType,
                                              G::ColorAttribute)};
    static const G::AttributeSet layout{3, sizeof(GraphVertex), attrs};
    auto *g = new G(layout, 0);
    g->setDrawingMode(G::DrawTriangles);
    setGeometry(g);
    setFlag(OwnsGeometry);
    setMaterial(new GraphMaterial(stars));
    setFlag(OwnsMaterial);
  }

  GraphVertex *begin(int count) {
    if (geometry()->vertexCount() != count)
      geometry()->allocate(count);
    markDirty(DirtyGeometry);
    return static_cast<GraphVertex *>(geometry()->vertexData());
  }
};

struct GraphInk {
  unsigned char red, green, blue, alpha;
  GraphInk(const QColor &color, double opacity)
      : red(color.red()), green(color.green()), blue(color.blue()),
        alpha(qRound(255 * std::clamp(opacity, 0., 1.))) {}

  GraphVertex vertex(QPointF p, float u, float v, float radius,
                     float bloom = 0) const {
    return {float(p.x()), float(p.y()), u,     v,    radius,
            bloom,        red,          green, blue, alpha};
  }
};

// The hovered note must stand out from the background. Use the same threshold
// as the titles in Scene.qml.
QColor focusInk(const QColor &background) {
  const bool light = background.redF() * .21 + background.greenF() * .72 +
                         background.blueF() * .07 >
                     .54;
  return light ? QColor(16, 16, 21) : QColor(244, 250, 255);
}

void quad(GraphVertex *&out, GraphVertex a, GraphVertex b, GraphVertex c,
          GraphVertex d) {
  *out++ = a;
  *out++ = b;
  *out++ = c;
  *out++ = a;
  *out++ = c;
  *out++ = d;
}
void disc(GraphVertex *&out, QPointF position, float radius, double dpr,
          const GraphInk &ink, bool ring = false, float bloom = 0) {
  const float r = (bloom > 0 ? 5.f : 1.f) * radius + (ring ? 1.2f : .5f);
  auto corner = [&](float x, float y) {
    return ink.vertex(position + QPointF(x, y) / dpr, x, y,
                      ring ? -radius : radius, bloom);
  };
  quad(out, corner(-r, -r), corner(r, -r), corner(r, r), corner(-r, r));
}
} // namespace

void GraphItem::drawFlat(QSGNode *root) {
  const double dpr = window()->effectiveDevicePixelRatio();
  // The moving point follows the directed edge. Several new links at the
  // same note share an expanding ring so its brightness stays bounded.
  const int dots = links.size();
  const int rings = dots + (strength > 0 ? added.size() : 0);
  const int notes = rings + (strength > 0 ? endpoints.size() : 0);
  const int count = notes + nodes.size();
  const double travel = pulseAge * pulseAge * (3 - 2 * pulseAge);
  // Bound individual batches for Qt backends with 16-bit element indices.
  constexpr int chunk = 10000;
  const int batches = (count + chunk - 1) / chunk;
  while (root->childCount() > batches)
    delete root->lastChild();
  while (root->childCount() < batches)
    root->appendChildNode(new GraphBatch);
  const QColor focusColor = focusInk(backgroundColor);
  GraphVertex *out = nullptr;
  for (int j = 0; j < count; ++j) {
    if (j % chunk == 0) {
      auto *batch = static_cast<GraphBatch *>(root->childAtIndex(j / chunk));
      out = batch->begin(6 * qMin(chunk, count - j));
    }
    if (j < links.size()) {
      const auto &l = links[j];
      const QPointF a = nodes[l.a].pos, b = nodes[l.b].pos;
      const QPointF delta = b - a;
      const double length = std::sqrt(QPointF::dotProduct(delta, delta));
      const QPointF n =
          QPointF(-delta.y(), delta.x()) / (qMax(0.001, length) * dpr);
      const bool active = focusIndex == l.a || focusIndex == l.b;
      double alpha =
          active ? 0.95 : linkOpacity * (focusIndex >= 0 ? 0.22 : 1.);
      if (l.fade)
        alpha *= l.fade > 0 ? progress : 1. - progress;
      const double flash = l.recent ? strength : 0.;
      const GraphInk ink(active ? accent
                                : pulseTint(linkColor, accent, flash * .9),
                         std::lerp(alpha, .95, flash));
      const float radius = .5 + .35 * flash * dpr;
      const float pad = radius + .5;
      const auto normal = n * pad;
      quad(out, ink.vertex(a - normal, 0, -pad, radius),
           ink.vertex(b - normal, 0, -pad, radius),
           ink.vertex(b + normal, 0, pad, radius),
           ink.vertex(a + normal, 0, pad, radius));
    } else if (j < rings) {
      const auto &link = links[added[j - dots]];
      const QPointF position =
          nodes[link.a].pos * (1 - travel) + nodes[link.b].pos * travel;
      disc(out, position, 2.2 * dpr, dpr,
           GraphInk(pulseTint(accent, nodeColor, .32), strength));
    } else if (j < notes) {
      const auto &n = nodes[endpoints[j - rings]];
      const float radius = (nodeScale * n.radius + 2. + 10. * pulseAge) * dpr;
      disc(out, n.pos, radius, dpr,
           GraphInk(accent, strength * n.opacity * .64), true);
    } else {
      const int i = j - notes;
      const auto &n = nodes[i];
      const bool focus = (i == focusIndex);
      const bool hub =
          !minimal && (n.degree >= 6 || (nodes.size() < 20 && n.degree >= 3));
      const bool dim = focusIndex >= 0 && !n.neighbor && !focus;
      const QColor color = focus               ? focusColor
                           : n.group.isValid() ? n.group
                           : ((hub && !grouped) || n.neighbor) ? accent
                                                               : nodeColor;
      const double flash = n.recent && !focus ? strength : 0.;
      const GraphInk ink(pulseTint(color, accent, flash * .82),
                         n.opacity * (dim ? 0.32 : 1.));
      const float radius =
          nodeScale * n.radius * dpr * (focus ? 1.3 : 1. + .24 * flash);
      disc(out, n.pos, radius, dpr, ink, false, bloom);
    }
  }
}
