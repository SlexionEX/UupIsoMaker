#pragma once

#include <QString>

class ZipHelper
{
public:
    // Uses the Windows built-in PowerShell Expand-Archive. Qt has no public
    // ZIP reader and the package is tiny (~10 KB), so no external dependency
    // is needed.
    static bool extract(const QString &zipPath, const QString &destDir, QString *error = nullptr);
};
