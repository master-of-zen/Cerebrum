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

// One procedurally generated atlas. Columns vary temperature and diffraction,
// rows vary brightness. Only the projected quads change from frame to frame.
struct SpriteBatch : QSGGeometryNode {
  QColor tint, base;
  std::unique_ptr<QSGTexture> atlas;
  explicit SpriteBatch(QQuickWindow *window, QColor accent, QColor nodeColor)
      : tint(accent), base(nodeColor) {
    constexpr int side = 128;
    QImage image(4 * side, 8 * side, QImage::Format_ARGB32_Premultiplied);
    for (int col = 0; col < 4; col++) {
      QColor hue = col == 0   ? nodeColor
                   : col == 1 ? QColor(255, 200, 145)
                              : accent;
      for (int j = 0; j < side; j++)
        for (int i = 0; i < side; i++) {
          double x = std::abs((i + 0.5) / 64. - 1.),
                 y = std::abs((j + 0.5) / 64. - 1.);
          double r = std::hypot(x, y);
          double core = std::exp(-r * r * 175.);
          double haze = 0.48 * std::exp(-r * 6.) + 0.13 * std::exp(-r * r * 6.);
          double rays =
              col == 3 ? 0.62 * std::exp(-std::min(x, y) * 95. - r * 4.) : 0.;
          double light = qMin(1., core * 1.9 + haze + rays);
          auto channel = [&](int c) {
            return int(c + (255 - c) * qMin(1., core * 1.65));
          };
          for (int row = 0; row < 8; row++) {
            auto pixel =
                qRgba(channel(hue.red()), channel(hue.green()),
                      channel(hue.blue()), int(255 * light * (row + 1) / 8.));
            image.setPixel(col * side + i, row * side + j, qPremultiply(pixel));
          }
        }
    }
    atlas.reset(window->createTextureFromImage(image));
    auto mat = new QSGTextureMaterial;
    mat->setTexture(atlas.get());
    mat->setFiltering(QSGTexture::Linear);
    setMaterial(mat);
    setFlag(OwnsMaterial);
    auto g =
        new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 0);
    g->setDrawingMode(QSGGeometry::DrawTriangles);
    setGeometry(g);
    setFlag(OwnsGeometry);
  }
};

void drawSprites(QQuickWindow *window, QSGNode *group,
                 const QVector<Node> &nodes, QColor accent, QColor nodeColor,
                 double scale, int focus, double strength) {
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
  if (group->firstChild() &&
      (static_cast<SpriteBatch *>(group->firstChild())->tint != accent ||
       static_cast<SpriteBatch *>(group->firstChild())->base != nodeColor)) {
    while (group->firstChild())
      delete group->firstChild();
  }
  while (group->childCount() < batches)
    group->appendChildNode(new SpriteBatch(window, accent, nodeColor));
  QSGGeometry::TexturedPoint2D *v = nullptr;
  for (int j = 0; j < indices.size(); j++) {
    if (j % chunk == 0) {
      auto batch = static_cast<SpriteBatch *>(group->childAtIndex(j / chunk));
      auto g = batch->geometry();
      int size = qMin(chunk, int(indices.size()) - j) * 6;
      if (g->vertexCount() != size)
        g->allocate(size);
      batch->markDirty(QSGNode::DirtyGeometry);
      v = g->vertexDataAsTexturedPoint2D();
    }
    int i = indices[j];
    auto &n = nodes[i];
    int col = n.degree >= 11 || i == focus ? 3
              : n.degree >= 3              ? 2
              : n.warm                     ? 1
                                           : 0;
    double intensity = std::clamp(0.8 * n.depth * n.depth, 0.2, 1.);
    if (focus >= 0)
      intensity = (i == focus || n.neighbor) ? 1. : 0.25;
    const double flash = n.recent ? strength : 0.;
    intensity = std::lerp(intensity, 1., flash);
    int row = qBound(0, int(intensity * 8), 7);
    double radius = scale * n.radius * 5.6 * n.depth *
                    (i == focus ? 1.55 : 1. + .48 * flash);
    auto corner = [&](float dx, float dy) {
      auto p = n.pos + QPointF(2 * dx - 1, 2 * dy - 1) * radius;
      (v++)->set(p.x(), p.y(), (col + 0.005 + 0.99 * dx) / 4.,
                 (row + 0.005 + 0.99 * dy) / 8.);
    };
    corner(0, 0);
    corner(1, 0);
    corner(1, 1);
    corner(0, 0);
    corner(1, 1);
    corner(0, 1);
  }
}
} // namespace
