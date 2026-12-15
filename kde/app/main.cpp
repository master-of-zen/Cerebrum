#include "desktop.h"
#include <QCommandLineParser>
#include <QDir>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>

int main(int argc, char **argv) {
  QGuiApplication app(argc, argv);
  app.setApplicationName("cerebrum");
  app.setApplicationDisplayName("Cerebrum");
  app.setDesktopFileName("io.github.master_of_zen.cerebrum");
  app.setApplicationVersion(CEREBRUM_VERSION);

  QCommandLineParser parser;
  parser.setApplicationDescription(
      "Preview and apply a live Markdown graph on KDE Plasma.");
  parser.addHelpOption();
  parser.addVersionOption();
  parser.addOption({"sample", "Start with the bundled sample vault."});
  parser.addOption(
      {"no-labels", "Always hide note and category names in the preview."});
  parser.addPositionalArgument("vault", "Preview this local folder.",
                               "[vault]");
  parser.process(app);
  auto inputs = parser.positionalArguments();
  if (inputs.size() > 1 || (!inputs.isEmpty() && parser.isSet("sample")))
    parser.showHelp(2);

  // A local build and the per-user bundle keep the launcher beside App.qml.
  // The distribution package puts its executable in /usr/bin.
  QDir root(app.applicationDirPath());
  if (!root.exists("App.qml") && !root.cd("../share/cerebrum")) {
    qCritical(
        "The Cerebrum application files are missing. Reinstall the package.");
    return 1;
  }
  app.setWindowIcon(QIcon(root.filePath("icons/cerebrum.svg")));
  Desktop desktop(root.absolutePath());
  QQmlApplicationEngine engine;
  engine.setInitialProperties(
      {{"desktop", QVariant::fromValue(&desktop)},
       {"useStartupVault", !inputs.isEmpty() || parser.isSet("sample")},
       {"startupVault", inputs.isEmpty()
                            ? QString()
                            : QFileInfo(inputs.first()).absoluteFilePath()}});
  engine.load(QUrl::fromLocalFile(root.filePath("App.qml")));
  if (engine.rootObjects().isEmpty())
    return 1;
  return app.exec();
}
