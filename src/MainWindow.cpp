#include "MainWindow.h"

#include <QApplication>
#include <QCheckBox>
#include <QComboBox>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFileDialog>
#include <QFileInfo>
#include <QFormLayout>
#include <QGroupBox>
#include <QHeaderView>
#include <QHBoxLayout>
#include <QLabel>
#include <QLineEdit>
#include <QMessageBox>
#include <QProgressBar>
#include <QPushButton>
#include <QScrollBar>
#include <QStandardPaths>
#include <QTableWidget>
#include <QTableWidgetItem>
#include <QTextEdit>
#include <QTimer>
#include <QUrl>
#include <QVBoxLayout>
#include <QGuiApplication>

namespace {

const char *kStyle = R"QSS(
QWidget {
    background: #070b14;
    color: #d6e4f0;
    font-family: "Segoe UI", "Microsoft YaHei";
    font-size: 13px;
}
QMainWindow::separator { background: #12243a; }
QLabel { background: transparent; }
QLineEdit, QComboBox {
    background: #0d1626;
    border: 1px solid #1d3a55;
    border-radius: 4px;
    padding: 6px 9px;
    color: #dff6ff;
    selection-background-color: #0a6b7a;
}
QLineEdit:focus, QComboBox:focus { border: 1px solid #00e5ff; }
QComboBox::drop-down { border: 0; width: 22px; }
QComboBox QAbstractItemView {
    background: #0d1626;
    border: 1px solid #1d3a55;
    selection-background-color: #0a6b7a;
}
QPushButton {
    background: #10243a;
    color: #a9e8f5;
    border: 1px solid #1e5b72;
    border-radius: 4px;
    padding: 7px 14px;
}
QPushButton:hover { background: #163550; border: 1px solid #00d8ef; }
QPushButton:disabled { background: #0c1520; color: #456070; border: 1px solid #1a2b3a; }
QPushButton#primary {
    background: qlineargradient(x1:0,y1:0,x2:1,y2:0, stop:0 #065869, stop:1 #0a8fa3);
    color: #ffffff;
    font-weight: bold;
    font-size: 14px;
    border: 1px solid #00e5ff;
    padding: 11px 18px;
}
QPushButton#primary:hover { background: qlineargradient(x1:0,y1:0,x2:1,y2:0, stop:0 #087a8e, stop:1 #12b7ce); }
QGroupBox {
    border: 1px solid #17334a;
    border-radius: 5px;
    margin-top: 14px;
    padding-top: 8px;
    font-weight: bold;
    color: #63e6f5;
}
QGroupBox::title { subcontrol-origin: margin; left: 10px; padding: 0 4px; }
QTableWidget {
    background: #0a1220;
    alternate-background-color: #0d1829;
    gridline-color: #152c40;
    border: 1px solid #17334a;
    border-radius: 4px;
    selection-background-color: #0c6675;
    selection-color: #ffffff;
}
QHeaderView::section {
    background: #102438;
    color: #7fd8e8;
    border: 0;
    border-bottom: 1px solid #1d5b72;
    padding: 6px;
    font-weight: bold;
}
QCheckBox { spacing: 8px; }
QCheckBox::indicator {
    width: 15px; height: 15px;
    border: 1px solid #25687d;
    border-radius: 3px;
    background: #0b1726;
}
QCheckBox::indicator:checked { background: #00c8dc; border: 1px solid #7ff6ff; }
QProgressBar {
    background: #0b1726;
    border: 1px solid #1d3a55;
    border-radius: 4px;
    height: 18px;
    text-align: center;
    color: #d6f8ff;
}
QProgressBar::chunk { background: qlineargradient(x1:0,y1:0,x2:1,y2:0, stop:0 #007e93, stop:1 #00e5ff); }
QTextEdit {
    background: #050a12;
    border: 1px solid #17334a;
    border-radius: 4px;
    font-family: "Cascadia Mono", Consolas, monospace;
    font-size: 12px;
    color: #9fd7c5;
}
QScrollBar:vertical { background: #091321; width: 10px; }
QScrollBar::handle:vertical { background: #1b4a5c; border-radius: 4px; }
)QSS";

QString escaped(const QString &s)
{
    return s.toHtmlEscaped();
}

} // namespace

MainWindow::MainWindow(QWidget *parent)
    : QMainWindow(parent)
{
    m_api = new UupApi(this);
    m_worker = new BuildWorker(this);
    buildUi();
    setStyleSheet(QString::fromUtf8(kStyle));
    setWindowTitle(QStringLiteral("Slexion Windows Image Foundry  ·  UUP → ISO"));

    connect(m_api, &UupApi::searchFinished, this, &MainWindow::onSearchDone);
    connect(m_api, &UupApi::packageFinished, this, &MainWindow::onPackageDone);
    connect(m_api, &UupApi::progress, this, [this](const QString &msg) {
        appendLog(msg, QStringLiteral("63e6f5"));
    });

    connect(m_worker, &BuildWorker::logLine, this, [this](const QString &line) {
        appendLog(line);
    });
    connect(m_worker, &BuildWorker::stageChanged, this, [this](const QString &stage) {
        m_stageLabel->setText(stage);
        appendLog(QStringLiteral("=== %1 ===").arg(stage), QStringLiteral("ffcc66"));
    });
    connect(m_worker, &BuildWorker::finished, this, &MainWindow::onBuildDone);

    appendLog(QStringLiteral("Slexion UUP Builder 1.0 — 官方 UUP dump 脚本自动拉取器"), QStringLiteral("00e5ff"));
    appendLog(QStringLiteral("提示：程序已请求管理员权限；工作目录不能包含空格。"), QStringLiteral("8fa9bd"));
}

MainWindow::~MainWindow() = default;

void MainWindow::buildUi()
{
    auto *central = new QWidget(this);
    setCentralWidget(central);
    auto *root = new QVBoxLayout(central);
    root->setContentsMargins(18, 14, 18, 14);
    root->setSpacing(10);

    auto *title = new QLabel(QStringLiteral("SLEXION // WINDOWS IMAGE FOUNDRY"), this);
    title->setStyleSheet(QStringLiteral("font-size:20px;font-weight:bold;color:#00e5ff;letter-spacing:1px;"));
    root->addWidget(title);
    auto *sub = new QLabel(QStringLiteral("UUP dump → 官方 Windows ISO · 自动拉取 / 校验 / 转换"), this);
    sub->setStyleSheet(QStringLiteral("color:#5f8fa8;margin-bottom:4px;"));
    root->addWidget(sub);

    // --- search row ---
    auto *searchRow = new QHBoxLayout();
    m_searchEdit = new QLineEdit(this);
    m_searchEdit->setPlaceholderText(QStringLiteral("搜索版本，例如：Windows 11 24H2 / Windows 10 22H2 / Windows Server 2025"));
    m_searchEdit->setText(QStringLiteral("Windows 11"));
    m_searchEdit->setMinimumHeight(34);
    m_archCombo = new QComboBox(this);
    m_archCombo->addItem(QStringLiteral("amd64"), QStringLiteral("amd64"));
    m_archCombo->addItem(QStringLiteral("arm64"), QStringLiteral("arm64"));
    m_archCombo->addItem(QStringLiteral("全部架构"), QString());
    m_searchButton = new QPushButton(QStringLiteral("搜索镜像"), this);
    m_searchButton->setMinimumHeight(34);
    searchRow->addWidget(m_searchEdit, 1);
    searchRow->addWidget(m_archCombo);
    searchRow->addWidget(m_searchButton);
    root->addLayout(searchRow);

    // --- results table ---
    m_table = new QTableWidget(0, 5, this);
    m_table->setHorizontalHeaderLabels(QStringList()
        << QStringLiteral("标题") << QStringLiteral("内部版本") << QStringLiteral("架构")
        << QStringLiteral("收录时间") << QStringLiteral("UUID"));
    m_table->setColumnHidden(4, true);
    m_table->horizontalHeader()->setSectionResizeMode(0, QHeaderView::Stretch);
    m_table->horizontalHeader()->setSectionResizeMode(1, QHeaderView::ResizeToContents);
    m_table->horizontalHeader()->setSectionResizeMode(2, QHeaderView::ResizeToContents);
    m_table->horizontalHeader()->setSectionResizeMode(3, QHeaderView::ResizeToContents);
    m_table->setSelectionBehavior(QAbstractItemView::SelectRows);
    m_table->setSelectionMode(QAbstractItemView::SingleSelection);
    m_table->setEditTriggers(QAbstractItemView::NoEditTriggers);
    m_table->setAlternatingRowColors(true);
    m_table->setMinimumHeight(170);
    root->addWidget(m_table, 1);

    // --- config group ---
    auto *config = new QGroupBox(QStringLiteral("镜像选项"), this);
    auto *cfg = new QGridLayout(config);
    int row = 0;
    cfg->addWidget(new QLabel(QStringLiteral("语言")), row, 0);
    m_langCombo = new QComboBox(this);
    const QVector<QPair<QString, QString>> langs = {
        {QStringLiteral("English (US)"), QStringLiteral("en-us")},
        {QStringLiteral("简体中文"), QStringLiteral("zh-cn")},
        {QStringLiteral("繁體中文"), QStringLiteral("zh-tw")},
        {QStringLiteral("English (UK)"), QStringLiteral("en-gb")},
        {QStringLiteral("日本語"), QStringLiteral("ja-jp")},
        {QStringLiteral("한국어"), QStringLiteral("ko-kr")},
        {QStringLiteral("Deutsch"), QStringLiteral("de-de")},
        {QStringLiteral("Français"), QStringLiteral("fr-fr")},
        {QStringLiteral("Español"), QStringLiteral("es-es")},
        {QStringLiteral("Português (BR)"), QStringLiteral("pt-br")},
        {QStringLiteral("Русский"), QStringLiteral("ru-ru")}
    };
    for (const auto &p : langs) m_langCombo->addItem(p.first, p.second);
    cfg->addWidget(m_langCombo, row, 1);

    cfg->addWidget(new QLabel(QStringLiteral("版本")), row, 2);
    m_editionCombo = new QComboBox(this);
    const QVector<QPair<QString, QString>> editions = {
        {QStringLiteral("Windows Pro"), QStringLiteral("professional")},
        {QStringLiteral("Windows Home"), QStringLiteral("home")},
        {QStringLiteral("Windows Education"), QStringLiteral("education")},
        {QStringLiteral("Windows Enterprise"), QStringLiteral("enterprise")},
        {QStringLiteral("Pro for Workstations"), QStringLiteral("professionalworkstation")},
        {QStringLiteral("Pro Education"), QStringLiteral("professionaleducation")},
        {QStringLiteral("IoT Enterprise"), QStringLiteral("iotenterprise")},
        {QStringLiteral("Server Standard"), QStringLiteral("serverstandard")}
    };
    for (const auto &p : editions) m_editionCombo->addItem(p.first, p.second);
    cfg->addWidget(m_editionCombo, row, 3);
    ++row;

    m_updatesCheck = new QCheckBox(QStringLiteral("集成最新更新"), this);
    m_updatesCheck->setChecked(true);
    m_cleanupCheck = new QCheckBox(QStringLiteral("组件清理"), this);
    m_cleanupCheck->setChecked(true);
    m_netfxCheck = new QCheckBox(QStringLiteral("集成 .NET 3.5"), this);
    m_esdCheck = new QCheckBox(QStringLiteral("ESD 压缩（更小更慢）"), this);
    cfg->addWidget(m_updatesCheck, row, 0, 1, 2);
    cfg->addWidget(m_cleanupCheck, row, 2);
    cfg->addWidget(m_netfxCheck, row, 3);
    cfg->addWidget(m_esdCheck, row, 4);
    ++row;

    cfg->addWidget(new QLabel(QStringLiteral("工作目录")), row, 0);
    m_outputEdit = new QLineEdit(this);
    const QString defDir = QStringLiteral("D:/SlexionUUPWork");
    m_outputEdit->setText(defDir);
    m_browseButton = new QPushButton(QStringLiteral("浏览…"), this);
    cfg->addWidget(m_outputEdit, row, 1, 1, 3);
    cfg->addWidget(m_browseButton, row, 4);
    root->addWidget(config);

    // --- action row ---
    auto *actions = new QHBoxLayout();
    m_startButton = new QPushButton(QStringLiteral("开始拉取并制作 ISO"), this);
    m_startButton->setObjectName(QStringLiteral("primary"));
    m_startButton->setMinimumHeight(42);
    m_cancelButton = new QPushButton(QStringLiteral("停止"), this);
    m_cancelButton->setEnabled(false);
    m_openButton = new QPushButton(QStringLiteral("打开 ISO 所在文件夹"), this);
    m_openButton->setEnabled(false);
    actions->addWidget(m_startButton, 1);
    actions->addWidget(m_cancelButton);
    actions->addWidget(m_openButton);
    root->addLayout(actions);

    // --- status + progress ---
    auto *statusRow = new QHBoxLayout();
    m_stageLabel = new QLabel(QStringLiteral("就绪"), this);
    m_stageLabel->setStyleSheet(QStringLiteral("color:#ffcc66;font-weight:bold;min-width:190px;"));
    m_progress = new QProgressBar(this);
    m_progress->setRange(0, 100);
    m_progress->setValue(0);
    m_statusLabel = new QLabel(QStringLiteral("选择版本后开始"), this);
    m_statusLabel->setStyleSheet(QStringLiteral("color:#7fa3b8;min-width:280px;"));
    statusRow->addWidget(m_stageLabel);
    statusRow->addWidget(m_progress, 1);
    statusRow->addWidget(m_statusLabel);
    root->addLayout(statusRow);

    m_log = new QTextEdit(this);
    m_log->setReadOnly(true);
    m_log->setMinimumHeight(150);
    root->addWidget(m_log, 1);

    connect(m_searchButton, &QPushButton::clicked, this, &MainWindow::onSearch);
    connect(m_searchEdit, &QLineEdit::returnPressed, this, &MainWindow::onSearch);
    connect(m_table, &QTableWidget::itemSelectionChanged, this, &MainWindow::onSelectionChanged);
    connect(m_browseButton, &QPushButton::clicked, this, &MainWindow::onPickOutputDir);
    connect(m_outputEdit, &QLineEdit::textChanged, this, &MainWindow::validateOutputDir);
    connect(m_startButton, &QPushButton::clicked, this, &MainWindow::onStart);
    connect(m_cancelButton, &QPushButton::clicked, this, &MainWindow::onCancel);
    connect(m_openButton, &QPushButton::clicked, this, &MainWindow::openOutputFolder);

    resize(1240, 860);
    setMinimumSize(940, 640);
}

void MainWindow::appendLog(const QString &line, const QString &color)
{
    if (line.isEmpty()) return;
    const QString text = color.isEmpty()
        ? escaped(line)
        : QStringLiteral("<span style='color:#%1'>%2</span>").arg(color, escaped(line));
    m_log->append(text);
    m_log->verticalScrollBar()->setValue(m_log->verticalScrollBar()->maximum());
}

void MainWindow::setBusy(bool busy)
{
    m_busy = busy;
    m_startButton->setEnabled(!busy && m_table->currentRow() >= 0);
    m_cancelButton->setEnabled(busy);
    m_searchButton->setEnabled(!busy);
    if (busy)
        m_progress->setRange(0, 0);
    else
        m_progress->setRange(0, 100);
}

void MainWindow::validateOutputDir()
{
    const QString dir = m_outputEdit->text().trimmed();
    if (dir.isEmpty() || dir.contains(QLatin1Char(' '))) {
        m_outputEdit->setStyleSheet(QStringLiteral("border:1px solid #ff5f6d;"));
        m_statusLabel->setText(QStringLiteral("工作目录不能为空或含空格"));
        m_startButton->setEnabled(false);
    } else {
        m_outputEdit->setStyleSheet(QStringLiteral(""));
        m_statusLabel->setText(QStringLiteral("工作目录 OK"));
        m_startButton->setEnabled(!m_busy && m_table->currentRow() >= 0);
    }
}

void MainWindow::onSearch()
{
    if (m_busy) return;
    m_searchButton->setEnabled(false);
    m_statusLabel->setText(QStringLiteral("搜索中…"));
    m_api->search(m_searchEdit->text(), m_archCombo->currentData().toString() == QStringLiteral("amd64"));
    QTimer::singleShot(8000, this, [this]() {
        if (!m_busy) m_searchButton->setEnabled(true);
    });
}

void MainWindow::onSearchDone(bool ok, const QString &message, const QVector<BuildEntry> &entries)
{
    m_searchButton->setEnabled(true);
    m_statusLabel->setText(message);
    if (!ok) {
        appendLog(message, QStringLiteral("ff6b7a"));
        return;
    }

    m_entries = entries;
    m_table->setRowCount(entries.size());
    for (int i = 0; i < entries.size(); ++i) {
        const BuildEntry &e = entries.at(i);
        auto *title = new QTableWidgetItem(e.title);
        auto *build = new QTableWidgetItem(e.build);
        auto *arch  = new QTableWidgetItem(e.arch);
        auto *date  = new QTableWidgetItem(
            QDateTime::fromSecsSinceEpoch(e.created).toString(QStringLiteral("yyyy-MM-dd")));
        auto *uuid  = new QTableWidgetItem(e.uuid);
        m_table->setItem(i, 0, title);
        m_table->setItem(i, 1, build);
        m_table->setItem(i, 2, arch);
        m_table->setItem(i, 3, date);
        m_table->setItem(i, 4, uuid);
    }
    if (entries.size() > 0) m_table->selectRow(0);
    appendLog(message, QStringLiteral("00e5ff"));
}

void MainWindow::onSelectionChanged()
{
    const int r = m_table->currentRow();
    m_startButton->setEnabled(!m_busy && r >= 0 && !m_outputEdit->text().trimmed().isEmpty()
                              && !m_outputEdit->text().contains(QLatin1Char(' ')));
    if (r >= 0 && r < m_entries.size())
        m_statusLabel->setText(QStringLiteral("已选择：%1").arg(m_entries.at(r).title));
}

QString MainWindow::selectedUuid() const
{
    const int r = m_table->currentRow();
    if (r < 0 || r >= m_entries.size()) return QString();
    return m_entries.at(r).uuid;
}

BuildEntry MainWindow::selectedEntry() const
{
    const int r = m_table->currentRow();
    if (r < 0 || r >= m_entries.size()) return BuildEntry();
    return m_entries.at(r);
}

void MainWindow::onPickOutputDir()
{
    const QString dir = QFileDialog::getExistingDirectory(
        this, QStringLiteral("选择工作目录（路径不能含空格）"), m_outputEdit->text());
    if (!dir.isEmpty())
        m_outputEdit->setText(QDir::toNativeSeparators(dir));
}

void MainWindow::onStart()
{
    if (m_busy) return;
    const BuildEntry entry = selectedEntry();
    if (entry.uuid.isEmpty()) {
        QMessageBox::warning(this, QStringLiteral("未选择版本"), QStringLiteral("请先在列表中选择一个镜像版本。"));
        return;
    }
    const QString workDir = m_outputEdit->text().trimmed();
    if (workDir.isEmpty() || workDir.contains(QLatin1Char(' '))) {
        QMessageBox::warning(this, QStringLiteral("目录不合法"),
                             QStringLiteral("官方转换脚本要求路径不含空格。请改到类似 %1 的目录。")
                                 .arg(QDir::home().filePath(
#ifdef Q_OS_WIN
                                     QStringLiteral("SlexionUUPWork")
#else
                                     QStringLiteral("uup-work")
#endif
                                     )));
        return;
    }
    if (!QDir().mkpath(workDir)) {
        QMessageBox::critical(this, QStringLiteral("无法创建目录"), workDir);
        return;
    }

    PackageOptions opts;
    opts.includeUpdates = m_updatesCheck->isChecked();
    opts.cleanup        = m_cleanupCheck->isChecked();
    opts.netfx          = m_netfxCheck->isChecked();
    opts.esd            = m_esdCheck->isChecked();

    const QString lang = m_langCombo->currentData().toString();
    const QString edition = m_editionCombo->currentData().toString();
    const QString pkgDir = QDir(workDir).filePath(QStringLiteral("_packages"));
    const QString zipPath = QDir(pkgDir).filePath(
        QStringLiteral("%1_%2_%3.zip").arg(entry.uuid.left(8), lang, edition));

    m_lastIso.clear();
    m_openButton->setEnabled(false);
    m_stageLabel->setText(QStringLiteral("生成脚本包"));
    setBusy(true);
    appendLog(QStringLiteral("目标：%1 · %2 · %3 · %4").arg(entry.title, entry.build, lang, edition),
              QStringLiteral("ffcc66"));
    m_api->fetchPackage(entry, lang, edition, opts, zipPath);
}

void MainWindow::onPackageDone(bool ok, const QString &message, const QString &zipPath)
{
    if (!ok) {
        setBusy(false);
        m_stageLabel->setText(QStringLiteral("失败"));
        m_statusLabel->setText(message);
        appendLog(message, QStringLiteral("ff6b7a"));
        return;
    }

    const BuildEntry entry = selectedEntry();
    const QString dir = QDir(m_outputEdit->text().trimmed())
                            .filePath(QStringLiteral("build_") + entry.uuid.left(8));
    setBusy(true);
    m_worker->start(zipPath, dir);
}

void MainWindow::onCancel()
{
    m_worker->cancel();
    m_cancelButton->setEnabled(false);
}

void MainWindow::onBuildDone(bool ok, const QString &message, const QString &isoPath)
{
    setBusy(false);
    m_statusLabel->setText(message);
    m_progress->setValue(100);
    appendLog(message, ok ? QStringLiteral("00e5ff") : QStringLiteral("ff6b7a"));

    if (ok && !isoPath.isEmpty()) {
        m_lastIso = isoPath;
        m_openButton->setEnabled(true);
        QMessageBox::information(this, QStringLiteral("ISO 已生成"), message);
    }
}

void MainWindow::openOutputFolder()
{
    if (m_lastIso.isEmpty()) return;
    QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(m_lastIso).absolutePath()));
}
