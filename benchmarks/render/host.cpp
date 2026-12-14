// A standalone Plasma stand-in. Nothing is installed into the desktop.
#include <QFile>
#include <QGuiApplication>
#include <QOffscreenSurface>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFunctions>
#include <QQuickGraphicsDevice>
#include <QQuickItem>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QQuickWindow>
#include <QSGFlatColorMaterial>
#include <QSGSimpleTextureNode>
#include <QtQuick/qsgtexture_platform.h>
#include <cstdio>

constexpr int widthPx = 1920, heightPx = 1080;

class Graph : public QQuickItem {
public:
  int count;
  const float *positions;
  GLuint texture;
  Graph(QQuickItem *parent, int n, const uchar *data, GLuint tex)
      : QQuickItem(parent), count(n),
        positions(reinterpret_cast<const float *>(data)), texture(tex) {
    setSize(QSizeF(widthPx, heightPx));
    setFlag(ItemHasContents);
  }

  QSGGeometryNode *batch(int vertices, unsigned mode, QColor color) {
    auto node = new QSGGeometryNode;
    auto g =
        new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), vertices);
    g->setDrawingMode(mode);
    node->setGeometry(g);
    node->setFlag(QSGNode::OwnsGeometry);
    auto material = new QSGFlatColorMaterial;
    material->setColor(color);
    node->setMaterial(material);
    node->setFlag(QSGNode::OwnsMaterial);
    return node;
  }

  QSGNode *updatePaintNode(QSGNode *root, UpdatePaintNodeData *) override {
    if (texture) {
      if (!root) {
        auto node = new QSGSimpleTextureNode;
        node->setTexture(QNativeInterface::QSGOpenGLTexture::fromNative(
            texture, window(), QSize(widthPx, heightPx)));
        node->setOwnsTexture(true);
        node->setRect(boundingRect());
        root = node;
      }
      root->markDirty(QSGNode::DirtyMaterial);
      return root;
    }
    if (!root) {
      root = new QSGNode;
      root->appendChildNode(
          batch(count * 6, QSGGeometry::DrawLines, QColor(51, 51, 51)));
      root->appendChildNode(
          batch(count * 6, QSGGeometry::DrawTriangles, Qt::white));
    }
    auto edges = static_cast<QSGGeometryNode *>(root->firstChild());
    auto dots = static_cast<QSGGeometryNode *>(root->lastChild());
    auto e = edges->geometry()->vertexDataAsPoint2D();
    auto d = dots->geometry()->vertexDataAsPoint2D();
    for (int i = 0; i < count; i++) {
      float x = positions[i * 2], y = positions[i * 2 + 1];
      for (int offset : {1, 2, 52}) {
        int j = (i + offset) % count;
        (e++)->set(x, y);
        (e++)->set(positions[j * 2], positions[j * 2 + 1]);
      }
      (d++)->set(x - 2, y - 2);
      (d++)->set(x + 2, y - 2);
      (d++)->set(x + 2, y + 2);
      (d++)->set(x - 2, y - 2);
      (d++)->set(x + 2, y + 2);
      (d++)->set(x - 2, y + 2);
    }
    edges->markDirty(QSGNode::DirtyGeometry);
    dots->markDirty(QSGNode::DirtyGeometry);
    return root;
  }
};

int main(int argc, char **argv) {
  QGuiApplication app(argc, argv);
  if (argc != 4)
    return 1;
  int count = QString(argv[1]).toInt();
  bool pixels = QString(argv[2]) == "pixels";
  QFile file(argv[3]);
  if (count < 32 || count > 100000 || !file.open(QFile::ReadOnly) ||
      file.size() != (pixels ? widthPx * heightPx * 4 : count * 8))
    return 2;
  auto data = file.map(0, file.size());
  if (!data)
    return 3;
  QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
  QOpenGLContext ctx;
  if (!ctx.create())
    return 4;
  QOffscreenSurface surface;
  surface.setFormat(ctx.format());
  surface.create();
  if (!ctx.makeCurrent(&surface))
    return 5;
  auto gl = ctx.functions();
  fprintf(stderr, "Qt GL: %s\n", gl->glGetString(GL_RENDERER));
  QOpenGLFramebufferObject target(widthPx, heightPx);
  QQuickRenderControl control;
  QQuickWindow win(&control);
  win.setColor(Qt::black);
  win.setGeometry(0, 0, widthPx, heightPx);
  win.setGraphicsDevice(QQuickGraphicsDevice::fromOpenGLContext(&ctx));
  if (!control.initialize())
    return 6;
  win.setRenderTarget(
      QQuickRenderTarget::fromOpenGLTexture(target.texture(), target.size()));
  GLuint texture = 0;
  if (pixels) {
    gl->glGenTextures(1, &texture);
    gl->glBindTexture(GL_TEXTURE_2D, texture);
    gl->glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, widthPx, heightPx, 0, GL_RGBA,
                     GL_UNSIGNED_BYTE, nullptr);
    gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  }
  Graph graph(win.contentItem(), count, data, texture);
  while (getchar() != EOF) {
    if (pixels) {
      gl->glActiveTexture(GL_TEXTURE0);
      gl->glBindTexture(GL_TEXTURE_2D, texture);
      gl->glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, widthPx, heightPx, GL_RGBA,
                          GL_UNSIGNED_BYTE, data);
    }
    graph.update();
    control.polishItems();
    control.beginFrame();
    control.sync();
    control.render();
    control.endFrame();
    gl->glFinish();
    if (gl->glGetError() != GL_NO_ERROR)
      return 7;
    putchar('x');
    fflush(stdout);
  }
  auto image = target.toImage();
  int white = 0, gray = 0;
  for (int y = 0; y < heightPx; y++)
    for (int x = 0; x < widthPx; x++) {
      int r = qRed(image.pixel(x, y));
      white += r > 200;
      gray += r > 20 && r < 100;
    }
  fprintf(stderr, "Final pixels: %d white, %d gray\n", white, gray);
  control.invalidate();
  if (texture)
    gl->glDeleteTextures(1, &texture);
  return white && gray ? 0 : 8;
}
