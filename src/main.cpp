// Balladeer — YouTube Music for Sailfish OS (a port of OpenTune), built for the Commodore Callback 8020.
// SPDX-License-Identifier: GPL-3.0-or-later
//
// All the app is QML + the Python backend in share/harbour-balladeer/python. The keypad layer
// (dpad8020.cpp) registers itself at startup, so main() only opens the window.
#include <sailfishapp.h>

#include <QGuiApplication>
#include <QQuickView>
#include <QScopedPointer>

int main(int argc, char *argv[])
{
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    app->setOrganizationName(QStringLiteral("org.isaakrichards"));
    app->setApplicationName(QStringLiteral("harbour-balladeer"));

    QScopedPointer<QQuickView> view(SailfishApp::createView());
    view->setSource(SailfishApp::pathToMainQml());
    view->show();
    return app->exec();
}
