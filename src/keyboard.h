#pragma once

#include <QObject>
#include <QStringList>

// Two keyboard helpers for QML (0.9 keyboard standard):
// - whether the last input was a key or the pointer, so a menu opened by
//   key starts on its first item and one opened by the pointer doesn't;
// - the keys Hyprland binds, so Settings can warn before Ji takes one.
class Keyboard : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool byKey READ byKey NOTIFY byKeyChanged)

public:
    explicit Keyboard(QObject *parent = nullptr);

    bool byKey() const { return m_byKey; }
    // Hyprland's binds as Qt key sequences ("Meta+Shift+Left"); empty
    // outside Hyprland or when hyprctl doesn't answer.
    Q_INVOKABLE QStringList hyprlandBinds() const;

signals:
    void byKeyChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void setByKey(bool on);
    bool m_byKey = false;
};
