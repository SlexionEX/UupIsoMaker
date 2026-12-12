#pragma once

#include <QMainWindow>
#include <QVector>
#include "UupApi.h"
#include "BuildWorker.h"

class QLineEdit;
class QComboBox;
class QPushButton;
class QTableWidget;
class QCheckBox;
class QProgressBar;
class QLabel;
class QTextEdit;

class MainWindow : public QMainWindow
{
    Q_OBJECT

public:
    explicit MainWindow(QWidget *parent = nullptr);
    ~MainWindow() override;

private slots:
    void onSearch();
    void onSearchDone(bool ok, const QString &message, const QVector<BuildEntry> &entries);
    void onPickOutputDir();
    void onStart();
    void onCancel();
    void onPackageDone(bool ok, const QString &message, const QString &zipPath);
    void onBuildDone(bool ok, const QString &message, const QString &isoPath);
    void onSelectionChanged();
    void openOutputFolder();

private:
    void buildUi();
    void appendLog(const QString &line, const QString &color = QString());
    void setBusy(bool busy);
    void validateOutputDir();
    QString selectedUuid() const;
    BuildEntry selectedEntry() const;

    UupApi *m_api = nullptr;
    BuildWorker *m_worker = nullptr;

    QLineEdit *m_searchEdit = nullptr;
    QComboBox *m_archCombo = nullptr;
    QPushButton *m_searchButton = nullptr;
    QTableWidget *m_table = nullptr;
    QComboBox *m_langCombo = nullptr;
    QComboBox *m_editionCombo = nullptr;
    QCheckBox *m_updatesCheck = nullptr;
    QCheckBox *m_cleanupCheck = nullptr;
    QCheckBox *m_netfxCheck = nullptr;
    QCheckBox *m_esdCheck = nullptr;
    QLineEdit *m_outputEdit = nullptr;
    QPushButton *m_browseButton = nullptr;
    QPushButton *m_startButton = nullptr;
    QPushButton *m_cancelButton = nullptr;
    QPushButton *m_openButton = nullptr;
    QProgressBar *m_progress = nullptr;
    QLabel *m_stageLabel = nullptr;
    QLabel *m_statusLabel = nullptr;
    QTextEdit *m_log = nullptr;

    QVector<BuildEntry> m_entries;
    QString m_lastIso;
    bool m_busy = false;
};
