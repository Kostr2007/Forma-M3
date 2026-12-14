#include "sound.hpp"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QtEndian>

using namespace Qt::StringLiterals;

namespace {
constexpr int bytesPerMs = 96; // 48 kHz mono signed 16-bit PCM
constexpr int minGap = 100;
constexpr int releaseMs = 4;
constexpr int leadMs = 12;

// The build produces canonical little-endian PCM WAVs using Python's wave module.
QByteArray load(const QDir &bank, const QString &cue)
{
    QFile file(bank.filePath(cue + u".wav"_s));
    if (!file.open(QIODevice::ReadOnly) || file.size() > 44 + 200 * bytesPerMs) return {};
    const auto data = file.readAll();
    if (data.size() <= 44 || data.size() % 2 || !data.startsWith("RIFF") ||
        data.mid(8,8) != "WAVEfmt " || data.mid(36,4) != "data" ||
        qFromLittleEndian<quint32>(data.data()+20) != 0x00010001 ||
        qFromLittleEndian<quint32>(data.data()+24) != 48000 ||
        qFromLittleEndian<quint16>(data.data()+34) != 16) return {};
    return data.mid(44);
}
}

SeamPlayer::SeamPlayer()
{
    const QDir bank(QCoreApplication::applicationDirPath() + u"/../share/forma-workspace-panel"_s);
    for (auto cue : {"contact","switch","tick","settle","space","near","far","back","short","snap","micTick","micEnd","uiTick","uiEnd","launch","confirm","cancel","open","close","notice"}) {
        const auto name = QString::fromLatin1(cue);
        samples.insert(name,load(bank,name));
    }
    gate.setSingleShot(true);
    gate.setTimerType(Qt::PreciseTimer);
    connect(&gate,&QTimer::timeout,this,&SeamPlayer::startVoice);
    pumpTimer.setTimerType(Qt::PreciseTimer);
    pumpTimer.setInterval(4);
    connect(&pumpTimer,&QTimer::timeout,this,&SeamPlayer::pump);
}

SeamPlayer::~SeamPlayer()
{
    for (auto *p : findChildren<QProcess *>()) {
        p->disconnect(this);
        if (p->state() != QProcess::NotRunning) {
            p->kill();
            p->waitForFinished(100);
        }
    }
}

void SeamPlayer::play(const QString &cue, int level, bool workspace)
{
    if (level <= 0 || samples.value(cue).isEmpty()) return;
    const int elapsed = attack.isValid() ? int(qMin<qint64>(1000,attack.elapsed())) : 1000;
    const bool rapid = workspace && lastWasSpace && elapsed < 170;
    gate.stop();
    release();
    opening = cue == u"open"_s || cue == u"launch"_s;
    pending = samples.value(rapid ? u"short"_s : cue);
    auto *pcm = pending.data();
    for (int i=0; i<pending.size(); i+=2)
        qToLittleEndian<qint16>(qFromLittleEndian<qint16>(pcm+i) * level / 100, pcm+i);
    lastWasSpace = workspace;
    if (rapid && elapsed < minGap)
        gate.start(minGap - elapsed);
    else
        startVoice();
}

void SeamPlayer::silence()
{
    gate.stop();
    pending.clear();
    lastWasSpace = false;
    release();
}

void SeamPlayer::release()
{
    if (!stream || cursor >= voice.size()) return;
    int size = qMin<int>(voice.size()-cursor, releaseMs*bytesPerMs);
    QByteArray tail = voice.mid(cursor,size);
    auto *pcm = tail.data();
    for (int i=0; i<size; i+=2)
        qToLittleEndian<qint16>(qFromLittleEndian<qint16>(pcm+i) * (size-i-2) / size, pcm+i);
    voice = tail;
    cursor = 0;
}

void SeamPlayer::startVoice()
{
    if (pending.isEmpty()) return;
    if (!stream) {
        auto program = QStandardPaths::findExecutable(u"pw-play"_s);
        QStringList args{u"--raw"_s,u"--rate=48000"_s,u"--channels=1"_s};
        if (program.isEmpty()) {
            program = QStandardPaths::findExecutable(u"paplay"_s);
            args << u"--format=s16le"_s << u"--latency-msec=6"_s;
        } else {
            args << u"--format=s16"_s << u"--latency=128"_s << u"--media-role=Event"_s << u"-"_s;
        }
        if (program.isEmpty()) { pending.clear(); return; }
        auto *p = new QProcess(this);
        stream = p;
        p->setStandardOutputFile(QProcess::nullDevice());
        p->setStandardErrorFile(QProcess::nullDevice());
        auto cleanup = [this,p] {
            if (p==stream) {
                stream=nullptr;
                pumpTimer.stop();
                voice.clear();
                cursor=0;
            }
            p->deleteLater();
        };
        connect(p,&QProcess::finished,this,cleanup);
        connect(p,&QProcess::errorOccurred,this,[cleanup](QProcess::ProcessError e){
            if (e==QProcess::FailedToStart) cleanup();
        });
        p->start(program,args,QIODevice::WriteOnly);
        // Give an idle sink a short silent lead, never queue another attack.
        if (opening) pending.prepend(QByteArray(24*bytesPerMs,0));
        voice.clear();
        cursor=written=0;
        clock.start();
        pumpTimer.start();
    }
    voice = voice.mid(cursor) + pending;
    cursor=0;
    pending.clear();
    attack.start();
    pump();
}

void SeamPlayer::pump()
{
    if (!stream) return;
    // Limit future audio so interruption can slope to zero at a sample boundary.
    const int due = (written == 0 && opening ? 72 : int(clock.elapsed()+leadMs))*bytesPerMs - written;
    if (due <= 0) return;
    if (due > 75*bytesPerMs || stream->bytesToWrite() > 60*bytesPerMs) {
        stream->kill();
        closeStream();
        return;
    }
    QByteArray packet = voice.mid(cursor,due);
    cursor += packet.size();
    if (packet.size()<due && gate.isActive()) packet.append(QByteArray(due-packet.size(),0));
    if (!packet.isEmpty()) {
        stream->write(packet);
        written += packet.size();
    }
    if (cursor==voice.size() && !gate.isActive()) closeStream();
}

void SeamPlayer::closeStream()
{
    pumpTimer.stop();
    stream->closeWriteChannel();
    // A disconnected or suspended sink must not replay the effect on reconnection.
    QTimer::singleShot(110,stream,&QProcess::kill);
    stream=nullptr;
    voice.clear();
    cursor=0;
}
