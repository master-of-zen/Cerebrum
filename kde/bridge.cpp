// Qt Quick adapter. The worker owns vault access, simulation and hit testing.
#include <QDir>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QProcess>
#include <QQmlExtensionPlugin>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QSGGeometryNode>
#include <QSGSimpleTextureNode>
#include <QSGVertexColorMaterial>
#include <QtEndian>
#include <cmath>
#include <cstring>
#include <dlfcn.h>
#include <numeric>
#include <utility>

namespace {
QString nativeDir() {
  Dl_info info{};
  dladdr(reinterpret_cast<void *>(&nativeDir), &info);
  return QFileInfo(QString::fromLocal8Bit(info.dli_fname)).absolutePath();
}
QString vaultPath(QString path) {
  if (path.startsWith("~/"))
    path.replace(0, 1, QDir::homePath());
  return path.isEmpty() ? QDir(nativeDir()).filePath("sample") : path;
}
struct Node {
  QString label;
  float radius;
  int degree;
  QPointF pos;
  bool neighbor = false;
  bool warm = false;
  bool recent = false;
  float depth = 1;
  float startRadius = 0, endRadius = 0, opacity = 1;
  QColor group;
};
struct Edge {
  int a, b;
  int fade = 0;
  bool recent = false;
};
QColor pulseTint(QColor base, QColor tint, double weight) {
  if (weight <= 0)
    return base;
  return QColor::fromRgbF(std::lerp(base.redF(), tint.redF(), weight),
                          std::lerp(base.greenF(), tint.greenF(), weight),
                          std::lerp(base.blueF(), tint.blueF(), weight));
}
} // namespace

class GraphItem : public QQuickItem {
  Q_OBJECT
  Q_PROPERTY(QVariantList labels READ labels NOTIFY changed)
  Q_PROPERTY(QString status READ status NOTIFY changed)
  Q_PROPERTY(int count READ count NOTIFY sessionChanged)
  Q_PROPERTY(int linkCount READ linkCount NOTIFY sessionChanged)
  Q_PROPERTY(int addedCount READ addedCount NOTIFY sessionChanged)
  Q_PROPERTY(bool sharedLayout READ sharedLayout NOTIFY sessionChanged)
  Q_PROPERTY(bool recalledLayout READ recalledLayout NOTIFY sessionChanged)
  Q_PROPERTY(bool hasChanges READ hasChanges NOTIFY sessionChanged)
  Q_PROPERTY(QVariantList recentLinks READ recentLinks NOTIFY sessionChanged)
  Q_PROPERTY(bool pulseEnabled MEMBER pulseEnabled NOTIFY appearance)
  Q_PROPERTY(bool pulsing READ pulsing NOTIFY pulseChanged)
  Q_PROPERTY(bool transitioning READ transitioning NOTIFY changed)
  Q_PROPERTY(int selected READ selected NOTIFY changed)
  Q_PROPERTY(QColor accent MEMBER accent NOTIFY appearance)
  Q_PROPERTY(QColor backgroundColor MEMBER backgroundColor NOTIFY appearance)
  Q_PROPERTY(QSizeF skySize MEMBER skySize NOTIFY appearance)
  Q_PROPERTY(QColor nodeColor MEMBER nodeColor NOTIFY appearance)
  Q_PROPERTY(QColor linkColor MEMBER linkColor NOTIFY appearance)
  Q_PROPERTY(
      QVariantMap colorRequest MEMBER colorRequest NOTIFY colorRequestChanged)
  Q_PROPERTY(QVariantMap colorStats READ colorStats NOTIFY colorStatsChanged)
  Q_PROPERTY(double nodeScale MEMBER nodeScale NOTIFY appearance)
  Q_PROPERTY(double linkOpacity MEMBER linkOpacity NOTIFY appearance)
  Q_PROPERTY(int labelLimit MEMBER labelLimit NOTIFY labelLimitChanged)
  Q_PROPERTY(int labelSize MEMBER labelSize NOTIFY appearance)
  Q_PROPERTY(bool minimal MEMBER minimal NOTIFY appearance)
  Q_PROPERTY(bool hoverLabelOnly MEMBER hoverLabelOnly NOTIFY appearance)
  QProcess *worker = nullptr;
  QByteArray incoming, pending;
  bool busy = false;
  bool sendColors = true;
  bool grouped = false;
  QVariantMap colorRequest, stats;
  bool spatial = false;
  int liveCount = 0;
  int liveLinkCount = 0;
  qint64 revision = 0;
  bool shared = false, recalled = false;
  QVector<int> added, endpoints;
  bool pulseEnabled = true;
  QElapsedTimer pulseClock;
  double pulseAge = 1, strength = 0;
  float progress = 1;
  bool moving = false;
  bool minimal = false;
  bool hoverLabelOnly = false;
  QVector<Node> nodes;
  QVector<Edge> links;
  QVector<int> order;
  int focusIndex = -1;
  QColor accent = QColor("#89caff");
  QColor backgroundColor = QColor("#050810");
  QSizeF skySize;
  QColor nodeColor = QColor("#a6b4c8");
  QColor linkColor = QColor("#93a5be");
  double nodeScale = 1, linkOpacity = 0.23;
  int labelLimit = 14, labelSize = 13;
  QString message;

  void stopPulse() {
    if (!pulseClock.isValid())
      return;
    pulseClock.invalidate();
    strength = 0;
    pulseAge = 1;
    emit pulseChanged();
    update();
  }
  void stop() {
    stopPulse();
    if (!worker)
      return;
    worker->disconnect(this);
    worker->kill();
    if (worker->state() != QProcess::NotRunning)
      worker->waitForFinished(100);
    worker->deleteLater();
    worker = nullptr;
  }
  void fail() {
    stop();
    message = tr(
        "Could not load the vault. Check the folder and its Markdown files.");
    cachedLabels = makeLabels();
    emit changed();
  }
  void receive() {
    incoming += worker->readAllStandardOutput();
    while (incoming.size() >= 4) {
      auto size = qFromLittleEndian<quint32>(incoming.constData());
      if (size > 64 * 1024 * 1024) {
        fail();
        return;
      }
      if (incoming.size() < size + 4)
        return;
      incoming.remove(0, 4);
      if (!size) {
        emit refresh();
        continue;
      }
      if (!decode(incoming.left(size))) {
        fail();
        return;
      }
      incoming.remove(0, size);
      busy = false;
      update();
      cachedLabels = makeLabels();
      emit changed();
      if (!pending.isEmpty())
        dispatch();
    }
  }
  bool decode(const QByteArray &bytes) {
    if (bytes.size() < 12)
      return false;
    const char *p = bytes.constData();
    auto length = qFromLittleEndian<quint32>(p);
    int focus = qFromLittleEndian<qint32>(p + 4);
    auto flags = qFromLittleEndian<quint32>(p + 8);
    spatial = flags & 1;
    const auto transition = (flags >> 1) & 1023;
    moving = transition || (flags & (1 << 11));
    progress = transition ? (transition - 1) / 1000.f : 1.f;
    int stride = spatial ? 12 : 8;
    if (length > bytes.size() - 12)
      return false;
    bool newRevision = false;
    const auto meta =
        length ? QJsonDocument::fromJson(bytes.mid(12, length)).object()
               : QJsonObject{};
    const bool topology =
        length && !(meta.size() == 1 && meta["paint"].isObject());
    if (topology) {
      if (!meta["nodes"].isArray() || !meta["links"].isArray())
        return false;
      QVector<Node> next;
      QVector<Edge> edges;
      const auto changes = meta["transition"].toObject();
      auto oldRadii = changes["radii"].toArray();
      auto records = meta["nodes"].toArray();
      const int nextCount = records.size();
      for (auto n : changes["removed"].toArray())
        records.append(n);
      if (bytes.size() != 12 + length + stride * records.size() || focus < -1 ||
          focus >= records.size())
        return false;
      for (auto n : records) {
        auto a = n.toArray();
        if (a.size() != 3)
          return false;
        next.append(
            Node{a[0].toString(), float(a[1].toDouble()), a[2].toInt(), {}});
      }
      for (int i = 0; i < next.size(); i++) {
        auto &n = next[i];
        n.warm = (qHash(n.label, 0) % 8) == 0;
        n.startRadius = i < oldRadii.size() ? oldRadii[i].toDouble() : n.radius;
        n.endRadius = i < nextCount ? n.radius : 0;
      }
      auto pairs = meta["links"].toArray();
      int liveLinks = pairs.size();
      for (auto l : changes["removedLinks"].toArray())
        pairs.append(l);
      for (auto l : pairs) {
        auto a = l.toArray();
        if (a.size() != 2)
          return false;
        int from = a[0].toInt(-1), to = a[1].toInt(-1);
        const int limit = edges.size() < liveLinks ? nextCount : next.size();
        if (from < 0 || to < 0 || from >= limit || to >= limit)
          return false;
        edges.append({from, to, edges.size() >= liveLinks ? -1 : 0});
      }
      QVector<int> newLinks, newEndpoints;
      const auto additions = changes.isEmpty()
                                 ? meta["addedLinks"].toArray()
                                 : changes["addedLinks"].toArray();
      for (auto index : additions) {
        int j = index.toInt(-1);
        if (j < 0 || j >= liveLinks || edges[j].recent)
          return false;
        auto &edge = edges[j];
        if (!changes.isEmpty())
          edge.fade = 1;
        newLinks.append(j);
        edge.recent = true;
        for (const int point : {edge.a, edge.b}) {
          if (!next[point].recent)
            newEndpoints.append(point);
          next[point].recent = true;
        }
      }
      const qint64 nextRevision = meta["revision"].toInteger();
      newRevision = nextRevision != revision;
      revision = nextRevision;
      shared = meta["sharedLayout"].toBool();
      recalled = meta["recalled"].toBool();
      liveCount = nextCount;
      liveLinkCount = liveLinks;
      added.swap(newLinks);
      endpoints.swap(newEndpoints);
      nodes.swap(next);
      links.swap(edges);
      order.resize(liveCount);
      std::iota(order.begin(), order.end(), 0);
      std::stable_sort(order.begin(), order.end(), [&](int i, int j) {
        return nodes[i].degree > nodes[j].degree;
      });
    } else if (bytes.size() != 12 + length + stride * nodes.size() ||
               focus < -1 || focus >= nodes.size()) {
      return false;
    }
    if (meta.contains("paint")) {
      const auto paint = meta["paint"].toObject();
      const auto colors = paint["colors"].toArray();
      if (!paint["colors"].isArray() ||
          (!colors.isEmpty() && colors.size() != liveCount))
        return false;
      grouped = !colors.isEmpty();
      const auto fading =
          meta["transition"].toObject()["removedColors"].toArray();
      if (!fading.isEmpty() && fading.size() != nodes.size() - liveCount)
        return false;
      for (int i = 0; i < nodes.size(); ++i) {
        if (grouped && i >= liveCount && fading.isEmpty())
          continue;
        const int rgb = !grouped        ? -1
                        : i < liveCount ? colors[i].toInt(-1)
                                        : fading[i - liveCount].toInt(-1);
        nodes[i].group =
            rgb >= 0 && rgb <= 0xffffff ? QColor::fromRgb(rgb) : QColor();
      }
      stats = paint["stats"].toObject().toVariantMap();
      emit colorStatsChanged();
    }
    focusIndex = focus;
    p += 12 + length;
    for (auto &n : nodes) {
      n.pos = {qFromLittleEndian<float>(p), qFromLittleEndian<float>(p + 4)};
      n.radius = n.startRadius + (n.endRadius - n.startRadius) * progress;
      n.opacity = n.startRadius == 0 ? progress
                  : n.endRadius == 0 ? 1 - progress
                                     : 1;
      n.neighbor = false;
      n.depth = spatial ? qFromLittleEndian<float>(p + 8) : 1;
      p += stride;
    }
    if (focus >= 0)
      for (auto edge : links) {
        if (edge.a == focus)
          nodes[edge.b].neighbor = true;
        if (edge.b == focus)
          nodes[edge.a].neighbor = true;
      }
    message = nodes.isEmpty() ? tr("No Markdown notes found") : QString();
    if (topology)
      emit sessionChanged();
    if (newRevision) {
      stopPulse();
      replayLinks();
    }
    return true;
  }
  void dispatch() {
    if (!worker || busy || pending.isEmpty())
      return;
    busy = true;
    if (sendColors) {
      const auto json = QJsonDocument::fromVariant(colorRequest)
                            .toJson(QJsonDocument::Compact);
      worker->write("colors " + json + '\n');
      sendColors = false;
    }
    worker->write(pending);
    pending.clear();
  }

public:
  GraphItem() {
    setFlag(ItemHasContents);
    connect(this, &GraphItem::colorRequestChanged, this, [this] {
      sendColors = true;
      emit refresh();
    });
    connect(this, &GraphItem::labelLimitChanged, this, &GraphItem::appearance);
    connect(this, &GraphItem::labelLimitChanged, this,
            &GraphItem::sessionChanged);
    connect(this, &GraphItem::appearance, this, [this] {
      if (!pulseEnabled)
        stopPulse();
      update();
      cachedLabels = makeLabels();
      emit changed();
    });
  }
  ~GraphItem() override { stop(); }
  Q_INVOKABLE void start(QString path) {
    stop();
    grouped = false;
    sendColors = true;
    stats.clear();
    emit colorStatsChanged();
    liveCount = 0;
    liveLinkCount = 0;
    shared = recalled = false;
    revision = 0;
    added.clear();
    endpoints.clear();
    moving = false;
    nodes.clear();
    links.clear();
    order.clear();
    focusIndex = -1;
    incoming.clear();
    pending.clear();
    busy = false;
    message = tr("Loading graph…");
    emit sessionChanged();
    update();
    cachedLabels = makeLabels();
    emit changed();
    worker = new QProcess(this);
    connect(worker, &QProcess::readyReadStandardOutput, this,
            &GraphItem::receive);
    connect(worker, &QProcess::errorOccurred, this, &GraphItem::fail);
    connect(worker, &QProcess::finished, this, &GraphItem::fail);
    worker->start(QDir(nativeDir()).filePath("cerebrum-worker"),
                  {"serve", vaultPath(path)});
  }
  Q_INVOKABLE void frame(double t, double x, double y, bool down, bool use3d,
                         double yaw, double pitch, double zoom, double speed,
                         const QVariantMap &forces, bool holdScale, bool galaxy) {
    if (!worker || width() < 1 || height() < 1)
      return;
    pending =
        QString(
            "%1 %2 %3 %4 %5 %6 %7 %8 %9 %10 %11 %12 %13 %14 %15 %16 %17 %18 %19\n")
            .arg(width())
            .arg(height())
            .arg(t, 0, 'f', 3)
            .arg(x)
            .arg(y)
            .arg(int(down))
            .arg(int(use3d))
            .arg(yaw)
            .arg(pitch)
            .arg(zoom)
            .arg(nodeScale)
            .arg(int(minimal))
            .arg(speed)
            .arg(forces.value("center", 100).toInt())
            .arg(forces.value("repel", 100).toInt())
            .arg(forces.value("link", 100).toInt())
            .arg(forces.value("distance", 100).toInt())
            .arg(int(holdScale))
            .arg(int(galaxy))
            .toLatin1();
    dispatch();
  }
  int count() const { return liveCount; }
  QVariantMap colorStats() const { return stats; }
  int linkCount() const { return liveLinkCount; }
  int addedCount() const { return added.size(); }
  bool sharedLayout() const { return shared; }
  bool recalledLayout() const { return recalled; }
  bool hasChanges() const { return revision != 0; }
  QVariantList recentLinks() const {
    QVariantList result;
    if (labelLimit <= 0)
      return result;
    for (int j : added) {
      const auto &edge = links[j];
      result.append(QVariantMap{{"source", nodes[edge.a].label},
                                {"target", nodes[edge.b].label}});
      if (result.size() == 4)
        break;
    }
    return result;
  }
  bool pulsing() const { return pulseClock.isValid(); }
  Q_INVOKABLE void replayLinks() {
    if (!pulseEnabled || added.isEmpty())
      return;
    pulseClock.start();
    pulseAge = strength = 0;
    emit pulseChanged();
    update();
  }
  Q_INVOKABLE void advancePulse() {
    if (!pulsing())
      return;
    pulseAge = pulseClock.elapsed() / 1650.;
    if (pulseAge >= 1) {
      stopPulse();
      return;
    }
    // A single, bounded, frame-capped pulse. No worker round trip for replay.
    // Keep simultaneous imports gentle while still tracing every new link.
    const double gain = std::sqrt(24. / std::max<qsizetype>(24, added.size()));
    strength = gain * std::pow(std::sin(pulseAge * 3.141592653589793), 2);
    update();
  }
  bool transitioning() const { return moving; }
  int selected() const { return focusIndex; }
  QString status() const { return message; }
  QVariantList labels() const { return cachedLabels; }
  QVariantList cachedLabels;
  QVariantList makeLabels() const {
    QVariantList result;
    if (labelLimit <= 0 || (hoverLabelOnly && focusIndex < 0) || width() <= 0 ||
        height() <= 0)
      return result;
    // Check only the horizontal strips a candidate touches. Dense clusters
    // reveal their labels gradually as zoom opens up space between dots.
    const int strip = qMax(1, labelSize * 2);
    const int last = int(height() / strip);
    QVector<QList<QRectF>> occupied(last + 1);
    auto row = [&](qreal y) { return qBound(0, int(y / strip), last); };
    auto reserve = [&](const QRectF &box) {
      for (int j = row(box.top()); j <= row(box.bottom()); ++j)
        occupied[j].append(box);
    };
    if (minimal && !hoverLabelOnly) {
      for (const auto &n : nodes) {
        const double r = n.radius * nodeScale + 1;
        QRectF dot(n.pos.x() - r, n.pos.y() - r, 2 * r, 2 * r);
        if (n.opacity >= 0.1 && boundingRect().intersects(dot))
          reserve(dot);
      }
    }
    auto add = [&](int i) {
      const auto &n = nodes[i];
      if (n.opacity < 0.1 || n.depth <= 0 || !boundingRect().contains(n.pos))
        return;
      if (spatial && i != focusIndex && n.depth < 0.94)
        return;
      qreal w = std::min(
          {width(), 18.5 * labelSize, n.label.size() * 0.6 * labelSize + 16});
      qreal h = std::ceil(1.3 * labelSize) + 5;
      qreal y = n.pos.y() + n.radius * nodeScale + 6;
      if (y + h + 2 > height())
        y = n.pos.y() - n.radius * nodeScale - h - 4;
      QRectF box(qBound(0., n.pos.x() - w / 2, std::max(0., width() - w)), y, w,
                 h);
      // A hovered title always wins, including at the fitted overview.
      if (i != focusIndex) {
        for (int j = row(box.top()); j <= row(box.bottom()); ++j)
          for (const auto &other : std::as_const(occupied[j]))
            if (box.intersects(other))
              return;
      }
      reserve(box);
      result.append(QVariantMap{
          {"title", n.label},
          {"left", box.x()},
          {"top", y},
          {"span", w},
          {"active", i == focusIndex},
          {"opacity", n.opacity},
          {"dim", focusIndex >= 0 && !n.neighbor && i != focusIndex}});
    };
    if (focusIndex >= 0)
      add(focusIndex);
    if (hoverLabelOnly)
      return result;
    for (int i : order) {
      if (result.size() >= (spatial ? qMin(7, labelLimit) : labelLimit))
        break;
      if (i != focusIndex)
        add(i);
    }
    return result;
  }
signals:
  void refresh();
  void changed();
  void sessionChanged();
  void pulseChanged();
  void labelLimitChanged();
  void colorRequestChanged();
  void colorStatsChanged();
  void appearance();

protected:
  void drawFlat(QSGNode *root);
  QSGNode *updatePaintNode(QSGNode *root, UpdatePaintNodeData *) override;
};

// Run library operations separately from the long-lived graph process.
class PresetIO : public QObject {
  Q_OBJECT
  QProcess process;

public:
  PresetIO() {
    connect(&process, &QProcess::finished, this,
            [this](int code, QProcess::ExitStatus status) {
              auto doc =
                  QJsonDocument::fromJson(process.readAllStandardOutput());
              auto error =
                  QString::fromUtf8(process.readAllStandardError()).trimmed();
              if (code || status != QProcess::NormalExit || !doc.isObject()) {
                emit finished({}, error.isEmpty()
                                      ? tr("Could not read the preset library.")
                                      : error);
              } else
                emit finished(doc.object().toVariantMap(), {});
            });
    connect(&process, &QProcess::errorOccurred, this,
            [this](QProcess::ProcessError e) {
              if (e == QProcess::FailedToStart)
                emit finished({}, process.errorString());
            });
  }
  ~PresetIO() override {
    process.disconnect(this);
    if (process.state() != QProcess::NotRunning)
      process.waitForFinished(500);
  }
  Q_INVOKABLE void request(const QVariantMap &command) {
    if (process.state() != QProcess::NotRunning)
      return;
    process.start(QDir(nativeDir()).filePath("cerebrum-worker"), {"presets"});
    process.write(
        QJsonDocument::fromVariant(command).toJson(QJsonDocument::Compact));
    process.closeWriteChannel();
  }
signals:
  void finished(QVariantMap result, QString error);
};

// Only alive while editing colors in Plasma settings. This worker streams
// aggregates for the selected vault without joining the live layout session.
class ColorInspector : public QObject {
  Q_OBJECT
  QProcess process;
  QString source;

public:
  ColorInspector() {
    connect(&process, &QProcess::readyReadStandardOutput, this, [this] {
      while (process.canReadLine()) {
        auto result = QJsonDocument::fromJson(process.readLine()).object();
        if (!source.isEmpty())
          emit updated(result["count"].toInt(-1),
                       result["stats"].toObject().toVariantMap());
      }
    });
    connect(&process, &QProcess::errorOccurred, this,
            [this](QProcess::ProcessError error) {
              if (error == QProcess::FailedToStart)
                emit updated(-1, {});
            });
    connect(&process, &QProcess::finished, this, [this] {
      if (!source.isEmpty())
        emit updated(-1, {});
    });
  }
  ~ColorInspector() override { stop(); }
  Q_INVOKABLE void stop() {
    source.clear();
    if (process.state() != QProcess::NotRunning) {
      process.kill();
      process.waitForFinished(100);
    }
  }
  Q_INVOKABLE void inspect(const QString &path, const QVariantMap &request) {
    auto vault = vaultPath(path);
    if (source != vault || process.state() == QProcess::NotRunning) {
      stop();
      source = vault;
      process.start(QDir(nativeDir()).filePath("cerebrum-worker"),
                    {"colors", source});
    }
    process.write(
        QJsonDocument::fromVariant(request).toJson(QJsonDocument::Compact) +
        '\n');
  }
signals:
  void updated(int count, QVariantMap stats);
};

class CerebrumPlugin : public QQmlExtensionPlugin {
  Q_OBJECT
  Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
  void registerTypes(const char *uri) override {
    qmlRegisterType<PresetIO>(uri, 1, 0, "PresetIO");
    qmlRegisterType<ColorInspector>(uri, 1, 0, "ColorInspector");
    qmlRegisterType<GraphItem>(uri, 1, 0, "GraphItem");
  }
};
#include "bridge.moc"

namespace {
QSGGeometryNode *batch(unsigned int mode) {
  auto node = new QSGGeometryNode;
  auto g = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
  g->setDrawingMode(mode);
  node->setGeometry(g);
  node->setFlag(QSGNode::OwnsGeometry);
  node->setMaterial(new QSGVertexColorMaterial);
  node->setFlag(QSGNode::OwnsMaterial);
  return node;
}
auto resizeBatch(QSGNode *node, int count) {
  auto geometry = static_cast<QSGGeometryNode *>(node)->geometry();
  if (geometry->vertexCount() != count)
    geometry->allocate(count);
  node->markDirty(QSGNode::DirtyGeometry);
  return geometry->vertexDataAsColoredPoint2D();
}
void vertex(QSGGeometry::ColoredPoint2D *&v, QPointF p, QColor c,
            double alpha) {
  alpha = qBound(0., alpha, 1.);
  (v++)->set(p.x(), p.y(), c.red() * alpha, c.green() * alpha, c.blue() * alpha,
             255 * alpha);
}
} // namespace
#include "flat.h"
#include "stars.h"
QSGNode *GraphItem::updatePaintNode(QSGNode *root, UpdatePaintNodeData *) {
  if (nodes.isEmpty()) {
    delete root;
    return nullptr;
  }
  auto previous = static_cast<SceneRoot *>(root);
  if (previous && (previous->space != spatial ||
                   (spatial && (previous->background != backgroundColor ||
                                previous->accent != accent)))) {
    delete root;
    root = nullptr;
  }
  if (!spatial) {
    if (!root)
      root = new SceneRoot(false, backgroundColor, accent);
    drawFlat(root);
    return root;
  }
  if (!root) {
    root = new SceneRoot(true, backgroundColor, accent);
    root->appendChildNode(sky(window(), backgroundColor, accent));
    root->appendChildNode(batch(QSGGeometry::DrawLines));
    root->appendChildNode(new QSGNode);
  }
  // The preview can reserve space for a panel while the star field stays
  // full bleed. The wallpaper always uses the item's own bounds.
  static_cast<QSGSimpleTextureNode *>(root->firstChild())
      ->setRect(QRectF(QPointF(), skySize.expandedTo(boundingRect().size())));
  auto e = resizeBatch(root->childAtIndex(1), links.size() * 2);
  for (auto l : links) {
    bool active = focusIndex == l.a || focusIndex == l.b;
    auto color = active ? accent : linkColor;
    double alpha = active ? 0.9 : linkOpacity * (focusIndex >= 0 ? 0.24 : 1.);
    const auto z = qMin(nodes[l.a].depth, nodes[l.b].depth);
    if (!active)
      alpha *= qBound(0., 0.65 * z * z, 1.4);
    if (l.fade != 0)
      alpha *= l.fade > 0 ? progress : 1 - progress;
    if (l.recent) {
      color = pulseTint(color, accent, strength);
      alpha = std::lerp(alpha, .96, strength);
    }
    if (z <= 0)
      alpha = 0;
    vertex(e, nodes[l.a].pos, color, alpha);
    vertex(e, nodes[l.b].pos, color, alpha);
  }
  drawSprites(root->lastChild(), nodes, accent, nodeColor, nodeScale,
              focusIndex, strength, grouped);
  return root;
}
