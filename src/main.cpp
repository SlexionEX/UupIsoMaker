#include <QApplication>
#include <QDir>
#include <QStandardPaths>
#include "MainWindow.h"

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Slexion UUP Builder"));
    app.setOrganizationName(QStringLiteral("Slexion"));
    app.setApplicationVersion(QStringLiteral("1.0.0"));

    // Keep the working directory predictable: the generated cmd scripts use
    // their own directory, but a few helpers still rely on the process cwd.
    QDir::setCurrent(QCoreApplication::applicationDirPath());

    MainWindow w;
    w.show();
    return app.exec();
}
