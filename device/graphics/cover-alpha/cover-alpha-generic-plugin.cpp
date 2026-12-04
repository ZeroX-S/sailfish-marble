#include <QGenericPlugin>
#include <QQuickWindow>

class MarbleCoverAlphaPlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QGenericPluginFactoryInterface"
                      FILE "marblecoveralpha.json")

public:
    explicit MarbleCoverAlphaPlugin(QObject *parent = 0)
        : QGenericPlugin(parent)
    {
    }

    QObject *create(const QString &, const QString &) override
    {
        QQuickWindow::setDefaultAlphaBuffer(true);
        return new QObject;
    }
};

#include "cover-alpha-generic-plugin.moc"
