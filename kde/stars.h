// Render-thread resources used by the constellation view.
namespace {
struct SceneRoot : QSGNode {
  bool space;
  QColor background, accent;
  SceneRoot(bool spatial, QColor bg, QColor tint)
      : space(spatial), background(bg), accent(tint) {}
};

QSGSimpleTextureNode *sky(QQuickWindow *window, QColor background,
                          QColor accent) {
  QImage image(1920, 1080, QImage::Format_ARGB32_Premultiplied);
  image.fill(background);
  QPainter painter(&image);
  auto cloud = [&](int x, int y, int radius, QColor color) {
    QRadialGradient gradient(x, y, radius);
    gradient.setColorAt(0, color);
    gradient.setColorAt(1, Qt::transparent);
    painter.fillRect(image.rect(), gradient);
  };
  auto cloudColor = accent;
  cloudColor.setAlpha(38);
  cloud(720, 420, 1030, cloudColor);
  auto secondary = QColor::fromHsv((accent.hsvHue() + 44) % 360,
                                   accent.hsvSaturation(), accent.value(), 24);
  cloud(1450, 740, 700, secondary);
  QRandomGenerator rng(2391);
  for (int i = 0; i < 3400; i++) {
    int alpha = 12 + int(140 * std::pow(rng.generateDouble(), 5));
    painter.setPen(QColor(191, 211, 255, alpha));
    painter.drawPoint(rng.bounded(1920), rng.bounded(1080));
  }
  painter.end();
  auto n = new QSGSimpleTextureNode;
  n->setTexture(window->createTextureFromImage(image));
  n->setOwnsTexture(true);
  n->setFiltering(QSGTexture::Linear);
  return n;
}

// Use the graph's tinted quads for every star, including user-defined colors.
// The fragment shader draws the core and halo without per-color textures.
void drawSprites(QSGNode *group, const QVector<GraphNode> &nodes, QColor accent,
                 QColor nodeColor, double scale, int focus, double strength,
                 bool grouped) {
  QVector<int> indices;
  for (int i = 0; i < nodes.size(); i++)
    if (nodes[i].depth > 0)
      indices.append(i);
  std::sort(indices.begin(), indices.end(),
            [&](int a, int b) { return nodes[a].depth < nodes[b].depth; });
  constexpr int chunk = 10000;
  int batches = (indices.size() + chunk - 1) / chunk;
  while (group->childCount() > batches)
    delete group->lastChild();
  while (group->childCount() < batches)
    group->appendChildNode(new GraphBatch(true));
  GraphVertex *v = nullptr;
  for (int j = 0; j < indices.size(); j++) {
    if (j % chunk == 0) {
      auto batch = static_cast<GraphBatch *>(group->childAtIndex(j / chunk));
      v = batch->begin(qMin(chunk, int(indices.size()) - j) * 6);
    }
    int i = indices[j];
    const auto &n = nodes[i];
    const bool rays = n.degree >= 11 || i == focus;
    QColor color = n.group.isValid()       ? n.group
                   : grouped               ? nodeColor
                   : rays || n.degree >= 3 ? accent
                   : n.warm                ? QColor(255, 200, 145)
                                           : nodeColor;
    double intensity = std::clamp(0.8 * n.depth * n.depth, 0.2, 1.);
    if (focus >= 0)
      intensity = (i == focus || n.neighbor) ? 1. : 0.25;
    const double flash = n.recent ? strength : 0.;
    intensity = std::lerp(intensity, 1., flash);
    const double radius = scale * n.radius * 5.6 * n.depth *
                          (i == focus ? 1.55 : 1. + .48 * flash);
    const GraphInk ink(pulseTint(color, Qt::white, flash * .30),
                       n.opacity * intensity);
    const float kind = (rays ? 2.f : 1.f) * (n.group.isValid() ? -1 : 1);
    auto corner = [&](float dx, float dy) {
      return ink.vertex(n.pos + QPointF(dx, dy) * radius, dx, dy, kind);
    };
    quad(v, corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1));
  }
}
} // namespace
