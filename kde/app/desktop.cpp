#include "desktop.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QScreen>
#include <QStandardPaths>
#include <QThread>
#include <QUrl>
#include <QtConcurrentRun>

namespace {
const QString plugin = QStringLiteral("io.github.master_of_zen.cerebrum");
const QString native = plugin + "/contents/ui/native/";

// Read only connected desktops in the current activity. Plasma can retain
// containments for disconnected screens. No user input is part of this script.
const QString inventory = QStringLiteral(R"JS(
(function () {
    const result = [];
    const defaults = {Vault:"", Spatial:false, FlatStyle:"", SpaceStyle:"",
        Hover:false, PulseLinks:true, Drift:true, Motion:0, Labels:14,
        NodeSize:100, LinkOpacity:23, Fps:20, Background:"#181b21", Accent:"#89caff"};
    for (const d of desktops()) {
        if (d.screen < 0 || d.screen >= screenCount) continue;
        const rect = screenGeometry(d.screen);
        const s = {id:d.id, screen:d.screen, activity:currentActivity(),
            plugin:d.wallpaperPlugin, x:rect.x, y:rect.y,
            width:rect.width, height:rect.height};
        if (s.plugin === "io.github.master_of_zen.cerebrum") {
            d.currentConfigGroup = ["Wallpaper", s.plugin, "General"];
            s.config = {};
            for (const k of Object.keys(defaults)) {
                const v = d.readConfig(k, defaults[k]);
                s.config[k] = typeof defaults[k] === "boolean" ? (v === true || v === "true" || v === 1)
                            : typeof defaults[k] === "number" ? Number(v) : String(v);
            }
        }
        result.push(s);
    }
    print(JSON.stringify({screens:result, count:screenCount}));
})();
)JS");

QDBusMessage call(const QString &method, const QVariantList &args) {
  auto msg = QDBusMessage::createMethodCall(
      "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", method);
  msg.setArguments(args);
  return QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
}

DesktopResult readScreens() {
  QDBusReply<QString> reply = call("evaluateScript", {inventory});
  if (!reply.isValid())
    return {
        {},
        QObject::tr("Connect to a KDE Plasma 6 session to apply wallpaper.")};
  const auto data = QJsonDocument::fromJson(reply.value().toUtf8()).object();
  const auto screens = data["screens"].toArray();
  QVariantList result;
  result.resize(screens.size());
  for (const auto &entry : screens) {
    const auto screen = entry.toObject();
    const int index = screen["screen"].toInt(-1);
    if (index < 0 || index >= result.size() || result[index].isValid()) {
      return {
          {},
          QObject::tr("Plasma is switching displays. Refresh to try again.")};
    }
    result[index] = screen.toVariantMap();
  }
  if (result.isEmpty() || result.size() != data["count"].toInt())
    return {
        {},
        QObject::tr("No active Plasma displays found. Refresh to try again.")};
  return {result, {}};
}

QString prepare(const QString &worker, const QVariantMap &draft,
                QVariantMap &values) {
  QProcess proc;
  proc.start(worker, {"wallpaper"});
  if (!proc.waitForStarted(3000))
    return QObject::tr(
        "Cannot start the Cerebrum worker. Reinstall the application.");
  proc.write(QJsonDocument::fromVariant(draft).toJson(QJsonDocument::Compact));
  proc.closeWriteChannel();
  if (!proc.waitForFinished(60000)) {
    proc.kill();
    proc.waitForFinished();
    return QObject::tr(
        "Vault validation timed out. Check the folder and try again.");
  }
  if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode()) {
    const auto error = QString::fromUtf8(proc.readAllStandardError()).trimmed();
    return error.isEmpty()
               ? QObject::tr("Could not check the wallpaper settings.")
               : error;
  }
  values = QJsonDocument::fromJson(proc.readAllStandardOutput())
               .object()
               .toVariantMap();
  if (values.keys() != QStringList{"FlatStyle", "Hover", "PulseLinks",
                                   "SpaceStyle", "Spatial", "Vault"})
    return QObject::tr(
        "The worker returned incompatible settings. Reinstall Cerebrum.");
  return {};
}

bool matches(const QVariantMap &screen, const QVariantMap &values) {
  if (screen["plugin"] != plugin)
    return false;
  const auto stored = screen["config"].toMap();
  for (auto it = values.cbegin(); it != values.cend(); ++it)
    if (stored.value(it.key()) != it.value())
      return false;
  return true;
}

DesktopResult applyDraft(const QString &worker, const QVariantList &last,
                         int selected, bool all, const QVariantMap &draft) {
  QVariantMap values;
  auto error = prepare(worker, draft, values);
  if (!error.isEmpty())
    return {{}, error};

  // On hotplug, screen numbers can be reassigned. Refuse a stale target
  // even when another display has taken over the same number.
  // Keep the original snapshots of untouched displays. Refreshing those
  // snapshots here could authorize a later write from an out-of-date draft.
  DesktopResult result{last, {}};
  for (int i = 0; i < last.size(); ++i) {
    if (!all && i != selected)
      continue;
    const auto fresh = readScreens();
    if (fresh.screens.size() != last.size() ||
        (all ? fresh.screens != result.screens : fresh.screens[i] != last[i])) {
      result.error = QObject::tr(
          "Desktop settings changed. Reload the displays before applying.");
      return result;
    }
    // Typed D-Bus parameters keep vault paths and color queries out of scripts.
    const auto reply = call("setWallpaper", {plugin, values, uint(i)});
    if (reply.type() == QDBusMessage::ErrorMessage) {
      result.error =
          QObject::tr("Plasma could not set the wallpaper on display %1.")
              .arg(i + 1);
      return result;
    }
    // Switching wallpaper plugins can take an event-loop turn in Plasma.
    bool verified = false;
    for (int n = 0; n < 12 && !verified; ++n) {
      if (n)
        QThread::msleep(100);
      const auto after = readScreens();
      if (!after.error.isEmpty() || after.screens.size() != last.size())
        break;
      const auto screen = after.screens[i].toMap();
      if (screen["id"] != last[i].toMap()["id"] ||
          screen["activity"] != last[i].toMap()["activity"])
        break;
      if (matches(screen, values)) {
        verified = true;
        ++result.applied;
        result.screens[i] = after.screens[i];
      }
    }
    if (!verified) {
      result.error =
          QObject::tr(
              "Could not verify display %1. Reload the desktop to check it.")
              .arg(i + 1);
      return result;
    }
  }
  return result;
}

QVariantList describe(const QVariantList &screens) {
  QVariantList list;
  for (const auto &item : screens) {
    auto s = item.toMap();
    const auto origin = QPoint(s["x"].toInt(), s["y"].toInt());
    const QSize size(s["width"].toInt(), s["height"].toInt());
    s["pixels"] =
        QStringLiteral("%1 × %2").arg(size.width()).arg(size.height());
    for (const auto *output : QGuiApplication::screens()) {
      if (output->geometry() != QRect(origin, size))
        continue;
      s["connector"] = output->name();
      s["pixels"] = QStringLiteral("%1 × %2")
                        .arg(qRound(output->geometry().width() *
                                    output->devicePixelRatio()))
                        .arg(qRound(output->geometry().height() *
                                    output->devicePixelRatio()));
      break;
    }
    list.append(s);
  }
  return list;
}
} // namespace

Desktop::Desktop(const QString &appDir) : directory(appDir) {
  connect(qGuiApp, &QGuiApplication::screenAdded, this,
          &Desktop::outputsChanged);
  connect(qGuiApp, &QGuiApplication::screenRemoved, this,
          &Desktop::outputsChanged);
  connect(&watcher, &QFutureWatcher<DesktopResult>::finished, this, [this] {
    const auto result = watcher.result();
    if (!result.screens.isEmpty())
      last = result.screens;
    pending = false;
    emit busyChanged();
    emit finished(describe(result.screens), result.error, result.applied);
  });
}

bool Desktop::installed() const {
  const auto root = QStandardPaths::locate(QStandardPaths::GenericDataLocation,
                                           "plasma/wallpapers/" + plugin,
                                           QStandardPaths::LocateDirectory);
  return !root.isEmpty() && QFileInfo::exists(root + "/metadata.json") &&
         QFileInfo(root + "/contents/ui/native/cerebrum-worker")
             .isExecutable() &&
         QFileInfo::exists(root + "/contents/ui/native/libcerebrum.so");
}

void Desktop::refresh() {
  if (pending)
    return;
  pending = true;
  emit busyChanged();
  emit installationChanged();
  watcher.setFuture(QtConcurrent::run(readScreens));
}

void Desktop::apply(int screen, bool all, const QVariantMap &draft) {
  if (pending)
    return;
  if (!installed() || screen < 0 || screen >= last.size()) {
    emit finished({}, tr("Check the installation and reload the displays."), 0);
    return;
  }
  pending = true;
  emit busyChanged();
  watcher.setFuture(QtConcurrent::run(
      applyDraft, directory + "/" + native + "cerebrum-worker", last, screen,
      all, draft));
}

QString Desktop::folder(const QUrl &url) const {
  const auto path = url.toLocalFile();
  return url.isLocalFile() && QFileInfo(path).isDir() ? path : QString();
}
QString Desktop::absolutePath(QString path) const {
  if (path.startsWith("~/"))
    path.replace(0, 1, QDir::homePath());
  return path;
}
QUrl Desktop::folderUrl(const QString &path) const {
  return QUrl::fromLocalFile(QFileInfo(path).isDir() ? path : QDir::homePath());
}
QString Desktop::displayPath(const QString &path) const {
  const auto home = QDir::homePath();
  return path.startsWith(home + "/") ? "~" + path.mid(home.size()) : path;
}
