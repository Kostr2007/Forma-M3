#pragma once
#include <QByteArray>
#include <QElapsedTimer>
#include <QHash>
#include <QProcess>
#include <QTimer>

// One voice. The gate retains only the latest confirmed move, never a playlist.
class SeamPlayer final : public QObject {
public:
    SeamPlayer();
    ~SeamPlayer() override;
    void play(const QString &cue, int level, bool workspace = false);
    void silence();

private:
    void startVoice();
    void pump();
    void release();
    void closeStream();

    QHash<QString,QByteArray> samples;
    QProcess *stream = nullptr;
    QTimer pumpTimer, gate;
    QElapsedTimer attack, clock;
    QByteArray voice, pending;
    int cursor = 0, written = 0;
    bool lastWasSpace = false, opening = false;
};
