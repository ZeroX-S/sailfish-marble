# Global Qt Quick cover alpha hook

This plugin restores Qt Quick's documented default alpha-buffer policy for
Sailfish applications that do not set it in their own startup code. Qt loads
`QT_QPA_GENERIC_PLUGINS` from `QGuiApplicationPrivate::init()`, before the
application's `main()` continues and before normal application code can create
a `QQuickWindow`.

The plugin calls `QQuickWindow::setDefaultAlphaBuffer(true)` from its generic
plugin `create()` method. Qt Quick then requests an 8-bit alpha channel for its
default surface format. The plugin is installed in Qt's standard `generic`
plugin directory and enabled through Sailjail's shared `Base.permission`.
It adds no sandbox permissions and does not use `LD_PRELOAD`.

Build with the Sailfish OS 5.3.0.22 Qt 5.6.3 SDK:

```sh
qmake cover-alpha-generic.pro
make
```

The output is `libmarblecoveralpha.so`, an AArch64 Qt generic plugin.
