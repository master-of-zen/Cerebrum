#pragma once

#include <QElapsedTimer>
#include <QJsonArray>
#include <QProcess>
#include <QQmlExtensionPlugin>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

struct GraphNode {
  QString label;
  // Optional vault-relative filename for the finder and Observatory.
  QString path;
  const QString &title() const { return path.isEmpty() ? label : path; }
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

struct GraphEdge {
  int a, b;
  int fade = 0;
  bool recent = false;
};

class GraphItem : public QQuickItem {
  Q_OBJECT
  QML_ELEMENT
  Q_PROPERTY(QVariantList labels READ labels NOTIFY changed)
  Q_PROPERTY(QString status READ status NOTIFY changed)
  Q_PROPERTY(QString unreadableNote READ unreadableNote NOTIFY changed)
  Q_PROPERTY(bool loading READ loading NOTIFY changed)
  Q_PROPERTY(bool retrying READ retrying NOTIFY changed)
  Q_PROPERTY(bool failed READ failed NOTIFY changed)
  Q_PROPERTY(int count READ count NOTIFY sessionChanged)
  Q_PROPERTY(int linkCount READ linkCount NOTIFY sessionChanged)
  Q_PROPERTY(int isolatedCount READ isolatedCount NOTIFY sessionChanged)
  Q_PROPERTY(int unresolvedCount READ unresolvedCount NOTIFY sessionChanged)
  Q_PROPERTY(int ambiguousCount READ ambiguousCount NOTIFY sessionChanged)
  Q_PROPERTY(bool polling READ polling NOTIFY sessionChanged)
  Q_PROPERTY(
      QVariantList referenceSources READ referenceSources NOTIFY sessionChanged)
  Q_PROPERTY(int addedCount READ addedCount NOTIFY sessionChanged)
  Q_PROPERTY(bool sharedLayout READ sharedLayout NOTIFY sessionChanged)
  Q_PROPERTY(bool recalledLayout READ recalledLayout NOTIFY sessionChanged)
  Q_PROPERTY(bool hasChanges READ hasChanges NOTIFY sessionChanged)
  Q_PROPERTY(QVariantList recentLinks READ recentLinks NOTIFY sessionChanged)
  Q_PROPERTY(bool pulseEnabled MEMBER pulseEnabled NOTIFY appearance)
  Q_PROPERTY(bool pulsing READ pulsing NOTIFY pulseChanged)
  Q_PROPERTY(bool transitioning READ transitioning NOTIFY changed)
  Q_PROPERTY(int selected READ selected NOTIFY changed)
  Q_PROPERTY(QVariantMap match READ match NOTIFY matchChanged)
  Q_PROPERTY(QColor accent MEMBER accent NOTIFY appearance)
  Q_PROPERTY(QColor backgroundColor MEMBER backgroundColor NOTIFY appearance)
  Q_PROPERTY(QSizeF skySize MEMBER skySize NOTIFY appearance)
  Q_PROPERTY(QPointF skyOrigin MEMBER skyOrigin NOTIFY appearance)
  Q_PROPERTY(double skyGlow MEMBER skyGlow NOTIFY appearance)
  Q_PROPERTY(double starDensity MEMBER starDensity NOTIFY appearance)
  Q_PROPERTY(QColor nodeColor MEMBER nodeColor NOTIFY appearance)
  Q_PROPERTY(QColor linkColor MEMBER linkColor NOTIFY appearance)
  Q_PROPERTY(
      QVariantMap colorRequest MEMBER colorRequest NOTIFY colorRequestChanged)
  Q_PROPERTY(QVariantMap colorStats READ colorStats NOTIFY colorStatsChanged)
  Q_PROPERTY(double nodeScale MEMBER nodeScale NOTIFY appearance)
  Q_PROPERTY(double bloom MEMBER bloom NOTIFY appearance)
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
  QVariantList cachedLabels;
  bool spatial = false;
  int liveCount = 0;
  int liveLinkCount = 0;
  int isolated = 0, unresolved = 0, ambiguous = 0;
  QJsonArray sources;
  qint64 revision = 0;
  bool shared = false, recalled = false, polled = false;
  QVector<int> added, endpoints;
  bool pulseEnabled = true;
  QElapsedTimer pulseClock;
  double pulseAge = 1, strength = 0;
  float progress = 1;
  bool moving = false;
  bool minimal = false;
  bool hoverLabelOnly = false;
  QVector<GraphNode> nodes;
  QVector<GraphEdge> links;
  QVector<int> order;
  int pointerIndex = -1, focusIndex = -1;
  QString query;
  QVector<int> matches;
  int currentMatch = 0;
  QColor accent = QColor("#89caff");
  QColor backgroundColor = QColor("#050810");
  QSizeF skySize;
  QPointF skyOrigin;
  double skyGlow = 1, starDensity = 1;
  QColor nodeColor = QColor("#a6b4c8");
  QColor linkColor = QColor("#93a5be");
  double nodeScale = 1, bloom = 0, linkOpacity = 0.23;
  int labelLimit = 14, labelSize = 13;
  bool awaitingFirstFrame = true;
  bool rescanPending = false;
  QString problem;
  QString failedNote;

  // Search is local to this preview. Never put the query into a worker
  // request, a shared layout or a preset. Exclude fading, deleted notes.
  void matchTitles(const QString &previous = {});
  void highlight();
  void stopPulse();
  void stop();
  void launch(const QString &path);
  void fail();
  void receive();
  bool decode(const QByteArray &bytes);
  void dispatch();

public:
  GraphItem();
  ~GraphItem() override { stop(); }
  Q_INVOKABLE void start(QString path);
  // Replace a failed worker and keep the last graph until it sends a new one.
  Q_INVOKABLE void restart(const QString &path);
  Q_INVOKABLE void frame(double t, double x, double y, bool down, bool use3d,
                         double yaw, double pitch, double zoom, double speed,
                         const QVariantMap &forces, bool holdScale,
                         bool galaxy);
  int count() const { return liveCount; }
  QVariantMap colorStats() const { return stats; }
  int linkCount() const { return liveLinkCount; }
  int isolatedCount() const { return isolated; }
  int unresolvedCount() const { return unresolved; }
  int ambiguousCount() const { return ambiguous; }
  // The worker rescans at an interval if the system has no file watches left.
  bool polling() const { return polled; }
  QVariantList referenceSources() const;
  int addedCount() const { return added.size(); }
  bool sharedLayout() const { return shared; }
  bool recalledLayout() const { return recalled; }
  bool hasChanges() const { return revision != 0; }
  QVariantList recentLinks() const;
  bool pulsing() const { return pulseClock.isValid(); }
  Q_INVOKABLE void replayLinks();
  Q_INVOKABLE void advancePulse();
  bool transitioning() const { return moving; }
  int selected() const { return pointerIndex; }
  QVariantMap match() const;
  Q_INVOKABLE void findNotes(const QString &text, int step);
  bool loading() const { return awaitingFirstFrame; }
  bool retrying() const { return rescanPending; }
  Q_INVOKABLE bool retryScan();
  bool failed() const { return !problem.isEmpty(); }
  QString status() const;
  QString unreadableNote() const {
    return labelLimit > 0 ? failedNote : QString();
  }
  QVariantList labels() const { return cachedLabels; }
  QVariantList makeLabels() const;
signals:
  void refresh();
  void workerFailed();
  void matchChanged();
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
  QML_ELEMENT
  QProcess process;

public:
  PresetIO();
  ~PresetIO() override;
  Q_INVOKABLE void request(const QVariantMap &command);
signals:
  void finished(QVariantMap result, QString error);
};

// Only alive while editing colors in Plasma settings. This worker streams
// aggregates for the selected vault without joining the live layout session.
class ColorInspector : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QProcess process;
  QString source;

public:
  ColorInspector();
  ~ColorInspector() override { stop(); }
  Q_INVOKABLE void stop();
  Q_INVOKABLE void inspect(const QString &path, const QVariantMap &request);
signals:
  void updated(int count, QVariantMap stats);
};

class CerebrumPlugin : public QQmlExtensionPlugin {
  Q_OBJECT
  Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
  void registerTypes(const char *uri) override;
};
