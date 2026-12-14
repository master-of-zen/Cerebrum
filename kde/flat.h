// The 2D graph needs no textures or per-note items. Links and discs share
// one shader and a vertex buffer, with links emitted behind the notes.
namespace {
class FlatShader final : public QSGMaterialShader {
public:
  FlatShader() {
    const QDir dir(nativeDir());
    setShaderFileName(VertexStage, dir.filePath("graph.vert.qsb"));
    setShaderFileName(FragmentStage, dir.filePath("graph.frag.qsb"));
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

class FlatMaterial final : public QSGMaterial {
public:
  FlatMaterial() {
    setFlag(Blending);
    setFlag(NoBatching);
  }
  QSGMaterialType *type() const override {
    static QSGMaterialType type;
    return &type;
  }
  QSGMaterialShader *
  createShader(QSGRendererInterface::RenderMode) const override {
    return new FlatShader;
  }
};

struct FlatVertex {
  float x, y, u, v, radius;
  unsigned char red, green, blue, alpha;
};

class FlatBatch final : public QSGGeometryNode {
public:
  FlatBatch() {
    using G = QSGGeometry;
    static const G::Attribute attrs[] = {
        G::Attribute::create(0, 2, G::FloatType, true),
        G::Attribute::create(1, 3, G::FloatType),
        G::Attribute::createWithAttributeType(2, 4, G::UnsignedByteType,
                                              G::ColorAttribute)};
    static const G::AttributeSet layout{3, sizeof(FlatVertex), attrs};
    auto *g = new G(layout, 0);
    g->setDrawingMode(G::DrawTriangles);
    setGeometry(g);
    setFlag(OwnsGeometry);
    setMaterial(new FlatMaterial);
    setFlag(OwnsMaterial);
  }

  FlatVertex *begin(int count) {
    if (geometry()->vertexCount() != count)
      geometry()->allocate(count);
    markDirty(DirtyGeometry);
    return static_cast<FlatVertex *>(geometry()->vertexData());
  }
};

struct FlatInk {
  unsigned char red, green, blue, alpha;
  FlatInk(const QColor &color, double opacity)
      : red(color.red()), green(color.green()), blue(color.blue()),
        alpha(qRound(255 * std::clamp(opacity, 0., 1.))) {}

  FlatVertex vertex(QPointF p, float u, float v, float radius) const {
    return {float(p.x()), float(p.y()), u, v, radius, red, green, blue, alpha};
  }
};

void quad(FlatVertex *&out, FlatVertex a, FlatVertex b, FlatVertex c,
          FlatVertex d) {
  *out++ = a;
  *out++ = b;
  *out++ = c;
  *out++ = a;
  *out++ = c;
  *out++ = d;
}
} // namespace

void GraphItem::drawFlat(QSGNode *root) {
  const double dpr = window()->effectiveDevicePixelRatio();
  const int count = links.size() + nodes.size();
  // Bound individual batches for Qt backends with 16-bit element indices.
  constexpr int chunk = 10000;
  const int batches = (count + chunk - 1) / chunk;
  while (root->childCount() > batches)
    delete root->lastChild();
  while (root->childCount() < batches)
    root->appendChildNode(new FlatBatch);
  FlatVertex *out = nullptr;
  for (int j = 0; j < count; ++j) {
    if (j % chunk == 0) {
      auto *batch = static_cast<FlatBatch *>(root->childAtIndex(j / chunk));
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
      const FlatInk ink(active ? accent : linkColor, alpha);
      quad(out, ink.vertex(a - n, 0, -1, .5), ink.vertex(b - n, 0, -1, .5),
           ink.vertex(b + n, 0, 1, .5), ink.vertex(a + n, 0, 1, .5));
    } else {
      const int i = j - links.size();
      const auto &n = nodes[i];
      const bool focus = (i == focusIndex);
      const bool hub =
          !minimal && (n.degree >= 6 || (nodes.size() < 20 && n.degree >= 3));
      const bool dim = focusIndex >= 0 && !n.neighbor && !focus;
      const QColor color = focus                 ? QColor(244, 250, 255)
                           : (hub || n.neighbor) ? accent
                                                 : nodeColor;
      const FlatInk ink(color, n.opacity * (dim ? 0.32 : 1.));
      const float radius = nodeScale * n.radius * dpr * (focus ? 1.3 : 1.);
      const float r = radius + .5f;
      auto corner = [&](float x, float y) {
        return ink.vertex(n.pos + QPointF(x, y) / dpr, x, y, radius);
      };
      quad(out, corner(-r, -r), corner(r, -r), corner(r, r), corner(-r, r));
    }
  }
}
