#include <QGenericPlugin>
#include <QGuiApplication>
#include <QQuickWindow>

class MarbleCoverAlphaPlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QGenericPluginFactoryInterface"
                      FILE "cover-alpha.json")

public:
    QObject *create(const QString &name, const QString &spec) override
    {
        Q_UNUSED(spec);
        if (name.compare(QStringLiteral("marblecoveralpha"), Qt::CaseInsensitive) != 0)
            return nullptr;

        if (QGuiApplication::platformName().startsWith(QStringLiteral("wayland"),
                                                        Qt::CaseInsensitive)) {
            QQuickWindow::setDefaultAlphaBuffer(true);
        }

        return new QObject();
    }
};

#include "cover-alpha-generic-plugin.moc"
