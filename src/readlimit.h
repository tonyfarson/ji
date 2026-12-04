#pragma once

#include <QByteArray>
#include <QFile>

// Ji's own files and the files it imports are small: a few hundred hosts are
// well under a megabyte. Anything past these limits is refused, not read, so a
// huge or hostile file can't freeze Ji or use up its memory (security review,
// 2026-12-04).
namespace ReadLimit {
constexpr qint64 hostsFile = 5 * 1024 * 1024;   // hosts.json and imported files
constexpr qint64 smallFile = 1024 * 1024;       // history.json, local.json

// The whole of an open file, or nothing when it is larger than `max`
// (then *tooBig is set).
inline QByteArray read(QFile &file, qint64 max, bool *tooBig = nullptr) {
    const bool over = file.size() > max;
    if (tooBig)
        *tooBig = over;
    return over ? QByteArray() : file.read(max + 1).left(max);
}
}
