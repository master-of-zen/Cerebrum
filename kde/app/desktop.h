#pragma once
#include <QFutureWatcher>
#include <QObject>
#include <QUrl>
#include <QVariant>

struct DesktopResult {
  QVariantList screens;
  QString error;
  int applied = 0;
};

// Only the standalone application links to D-Bus. The wallpaper plugin has
// no authority to change desktop settings or start another application.
class Desktop : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
  Q_PROPERTY(bool installed READ installed NOTIFY installationChanged)
public:
  explicit Desktop(const QString &appDir);
  bool busy() const { return pending; }
  bool installed() const;
  Q_INVOKABLE void refresh();
  Q_INVOKABLE void apply(int screen, bool all, const QVariantMap &draft);
  Q_INVOKABLE QString folder(const QUrl &url) const;
  Q_INVOKABLE QString absolutePath(QString path) const;
  Q_INVOKABLE QUrl folderUrl(const QString &path) const;
  Q_INVOKABLE QString displayPath(const QString &path) const;

signals:
  void busyChanged();
  void installationChanged();
  void finished(QVariantList screens, QString problem, int applied);
  void outputsChanged();

private:
  QString directory;
  bool pending = false;
  QFutureWatcher<DesktopResult> watcher;
  QVariantList last;
};
