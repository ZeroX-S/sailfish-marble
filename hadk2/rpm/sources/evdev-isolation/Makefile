QT_INC = ../qt/usr/include/qt5
QT_LIB = ../qt/usr/lib64
MOC = ../qt/usr/lib64/qt5/bin/moc
ELF_LOADER = /lib/ld-linux-aarch64.so.1

libmarblecoveralpha.so: cover-alpha-generic-plugin.cpp cover-alpha-generic-plugin.moc
	$(CXX) -std=c++11 -O2 -fPIC -fvisibility=hidden -Wall -Wextra -shared \
	    -isystem $(QT_INC) -isystem $(QT_INC)/QtCore -isystem $(QT_INC)/QtGui \
	    -isystem ../qt/usr/include -isystem $(QT_INC)/QtQuick -isystem $(QT_INC)/QtQml -isystem $(QT_INC)/QtNetwork \
	    -o $@ $< -L$(QT_LIB) -Wl,--no-as-needed \
	    -l:libQt5Quick.so.5 -l:libQt5Gui.so.5 -l:libQt5Core.so.5 \
	    -lstdc++ -lgcc_s -l:libc.so.6 $(ELF_LOADER) -Wl,--as-needed

cover-alpha-generic-plugin.moc: cover-alpha-generic-plugin.cpp cover-alpha.json
	LD_LIBRARY_PATH=$(QT_LIB) $(MOC) -o $@ $<
