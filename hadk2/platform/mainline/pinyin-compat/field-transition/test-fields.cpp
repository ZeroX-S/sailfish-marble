#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlPropertyMap>
#include <QScopedPointer>
#include <QSettings>
#include <QTextStream>
#include <QUrl>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    // The headless guest has no Maliit Wayland client. Capture its editor calls
    // while loading the production handler, keyboard base type, and dictionary.
    qmlRegisterType<QObject>("com.meego.maliitquick", 1, 0, "HeadlessEditor");

    QQmlEngine engine;
    QQmlPropertyMap maliit;
    maliit.insert("PreeditDefault", 0);
    engine.rootContext()->setContextProperty("Maliit", &maliit);

    QQmlComponent probe(&engine);
    probe.setData(R"qml(
import QtQuick 2.0
import com.jolla.keyboard 1.0

Item {
    id: fixture
    property alias editor: editor
    property alias testKeyboard: testKeyboard
    property string failure

    LayoutModel {
        id: installedLayouts
        filter: LayoutModel.ShowAll
    }

    InputHandlerManager {
        id: handlerManager
    }

    QtObject {
        id: editor
        property bool hiddenText: false
        property bool predictionEnabled: true
        property string preedit
        property string committed

        function sendPreedit(text) {
            preedit = text
        }

        function sendCommit(text) {
            committed = text
            preedit = ""
        }
    }

    QtObject {
        id: testKeyboard
        property int characterKeyCounter
        property int shiftResets
        function resetShift() { ++shiftResets }
    }

    Item {
        id: key
        property int keyType: KeyType.CharacterKey
        property int key
        property string text
    }

    function click(handler, keycode, text) {
        key.key = keycode
        key.text = text
        handler._handleKeyClick(key)
        handler._handleKeyRelease()
    }

    function check(layoutName, handlerName, handlerUrl) {
        try {
            return checkLayout(layoutName, handlerName, handlerUrl)
        } catch (error) {
            failure = error.toString() + " at " + error.stack
            return false
        }
    }

    function checkLayout(layoutName, handlerName, handlerUrl) {
        var index = installedLayouts.getLayoutIndex(layoutName)
        if (index < 0 || installedLayouts.get(index).handler !== handlerName) {
            failure = "stock keyboard LayoutModel did not resolve " + layoutName + " to " + handlerName
            return false
        }
        editor.preedit = ""
        editor.committed = ""
        testKeyboard.characterKeyCounter = 0
        testKeyboard.shiftResets = 0
        var source = Qt.createComponent(handlerUrl)
        if (source.status !== Component.Ready) {
            failure = source.errorString()
            return false
        }
        var handler = handlerManager.createInstance(source, fixture)
        if (!handler) {
            failure = "stock handler manager returned no item: " + source.errorString()
            return false
        }
        var reading = "nihao"
        for (var i = 0; i < reading.length; ++i) {
            var letter = reading.charAt(i)
            click(handler, letter.toUpperCase().charCodeAt(0), letter)
            var prefix = reading.slice(0, i + 1)
            if (handler.reading !== prefix || editor.preedit !== prefix) {
                failure = "missing preedit for " + prefix
                return false
            }
        }
        if (testKeyboard.shiftResets !== reading.length || editor.committed.length) {
            failure = "key click did not stay in Pinyin composition"
            return false
        }
        if (handler.candidates.indexOf("你好") < 0) {
            failure = "missing nihao conversion"
            return false
        }
        click(handler, Qt.Key_Backspace, "")
        if (handler.reading !== "niha" || editor.preedit !== "niha") {
            failure = "backspace did not update preedit"
            return false
        }
        click(handler, Qt.Key_O, "o")
        var candidate = handler.candidates.indexOf("你好")
        if (candidate < 0) {
            failure = "candidate disappeared after re-entering the last key"
            return false
        }
        handler.select(handler.candidates[candidate], candidate)
        if (editor.committed !== "你好" || editor.preedit !== "" ||
                handler.reading !== "" || handler.candidates.length !== 0) {
            failure = "candidate selection did not commit and clear composition"
            return false
        }
        var failed = []
        for (var context = 0; context < 2; ++context) {
            handler.reset()
            editor.preedit = ""
            editor.committed = ""
            for (var j = 0; j < reading.length; ++j) {
                var code = reading.charAt(j)
                click(handler, code.toUpperCase().charCodeAt(0), code)
            }
            if (handler.candidates.indexOf("你好") < 0) {
                failure = "missing test candidate"
                return false
            }
            var oldIndex = handler.candidates.indexOf("你好")
            var oldText = handler.candidates[oldIndex]
            // A new editor context, with only synthetic input.
            editor.preedit = ""
            if (context === 0)
                editor.hiddenText = true
            else
                editor.predictionEnabled = false
            if (handler.reading.length || handler.candidates.length)
                failed.push("retained-" + context)
            handler.select(oldText, oldIndex)
            if (editor.committed.length || editor.preedit.length)
                failed.push("late-selection-" + context)
            editor.committed = ""
            click(handler, Qt.Key_A, "a")
            // The stock InputHandler falls back to direct text when the
            // predictive handler declines a key. A plain "a" must still work.
            if (handler.reading.length || editor.preedit.length || editor.committed !== "a")
                failed.push("plain-key-" + context + "-raw=" + (editor.committed === "a") +
                            "-count=" + editor.committed.length)
            editor.committed = ""
            editor.hiddenText = false
            editor.predictionEnabled = true
            if (handler.reading.length || handler.candidates.length)
                failed.push("resume-" + context)
            handler.select(oldText, oldIndex)
            if (editor.committed.length || editor.preedit.length)
                failed.push("empty-selection-" + context)
            editor.committed = ""
            click(handler, Qt.Key_N, "N")
            if (handler.reading !== "n" || editor.preedit !== "n")
                failed.push("new-field-" + context)
            click(handler, Qt.Key_Backspace, "")
            if (handler.reading.length || editor.preedit.length)
                failed.push("backspace-" + context)
        }
        if (failed.length) {
            failure = failed.join(",")
            return false
        }
        handlerManager.deleteInstance(handler)
        return true
    }
}
)qml", QUrl("file:///run/marble-pinyin-probe.qml"));

    QScopedPointer<QObject> fixture(probe.create());
    QTextStream error(stderr);
    if (!fixture) {
        error << probe.errorString();
        return 1;
    }
    engine.rootContext()->setContextProperty("MInputMethodQuick", fixture->property("editor"));
    engine.rootContext()->setContextProperty("keyboard", fixture->property("testKeyboard"));

    const QString base = "/usr/share/maliit/plugins/com/jolla";
    const QString production = "MarblePinyinInputHandler.qml";
    struct Layout {
        const char *file;
        const char *config;
        const char *handler;
    };
    const Layout layouts[] = {
        {"zh_cn_pinyin.qml", "layouts_chinese.conf", "Xt9CpInputHandler.qml"},
        {"marble_zh_cn_pinyin.qml", "marble_zh_cn_pinyin.conf", "MarblePinyinInputHandler.qml"},
    };

    QTextStream output(stdout);
    output.setCodec("UTF-8");
    int failures = 0;
    for (const auto &layout : layouts) {
        const QString layoutFile = base + "/layouts/" + layout.file;
        const QString layoutSource = base + "/layouts/zh_cn_pinyin.qml";
        QSettings settings(base + "/layouts/" + layout.config, QSettings::IniFormat);
        const QString handler = settings.value(QString(layout.file) + "/handler").toString();
        const QString handlerFile = base + "/handlers/" + handler;
        const QString handlerSource = base + "/handlers/" + production;
        if (settings.status() != QSettings::NoError || handler != layout.handler ||
            QFileInfo(layoutFile).canonicalFilePath() != layoutSource ||
            QFileInfo(handlerFile).canonicalFilePath() != handlerSource) {
            error << "Invalid installed layout mapping for " << layout.file << endl;
            return 1;
        }

        QVariant passed;
        const QString requested = (argc == 2) ? QString::fromLocal8Bit(argv[1]) + "/" + handler : handlerFile;
        const QVariant handlerUrl = QUrl::fromLocalFile(requested);
        const QVariant layoutName = QString::fromLatin1(layout.file);
        const QVariant handlerName = handler;
        if (!QMetaObject::invokeMethod(fixture.data(), "check", Q_RETURN_ARG(QVariant, passed),
                                      Q_ARG(QVariant, layoutName), Q_ARG(QVariant, handlerName),
                                      Q_ARG(QVariant, handlerUrl)) || !passed.toBool()) {
            error << layout.file << ": " << fixture->property("failure").toString() << endl;
            ++failures; continue;
        }
        output << "marble_private_pinyin=pass|layout=" << layout.file << "|handler=" << handler
               << QStringLiteral("|nihao=你好|backspace=niha|commit=你好|reset=clean|hidden=clear|prediction_off=clear|late_selection=ignored") << endl;
    }
    return failures ? 3 : 0;
}
