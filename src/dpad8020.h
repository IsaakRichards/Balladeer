// fintube8020 — d-pad / keypad navigation layer for Silica apps on the Commodore Callback 8020.
//
// Dropped into an app at build time by scripts/patch.py. It is app-agnostic: it never touches
// the app's pages, it reads whatever is on screen. Arrow keys move a focus ring between the
// things you could tap; Select sends a real (synthesised) tap to the one in the ring, so every
// Silica control behaves exactly as if touched. Registers itself as the QML type
// `Dpad8020Native 1.0 / Dpad8020` at startup, so the app's main() needs no changes.
//
// Qt 5.6 / C++11 only — that is what the Sailfish OS 5.0 build target ships.
#ifndef DPAD8020_H
#define DPAD8020_H

#include <QQuickItem>
#include <QPointer>
#include <QTimer>
#include <QHash>
#include <QList>
#include <QStringList>
#include <QVariantList>

class QQuickWindow;
class QKeyEvent;

class Dpad8020 : public QQuickItem
{
    Q_OBJECT
    // Focus ring geometry, in this item's coordinates (the layer fills the window).
    Q_PROPERTY(QRectF focusRect READ focusRect NOTIFY focusRectChanged)
    Q_PROPERTY(bool ringVisible READ ringVisible NOTIFY ringVisibleChanged)
    // "nav" | "menu" | "help" | "learn"
    Q_PROPERTY(QString mode READ mode NOTIFY modeChanged)
    Q_PROPERTY(QStringList menuModel READ menuModel NOTIFY menuChanged)
    Q_PROPERTY(int menuIndex READ menuIndex NOTIFY menuChanged)
    Q_PROPERTY(QString learnPrompt READ learnPrompt NOTIFY learnChanged)
    Q_PROPERTY(int learnSecondsLeft READ learnSecondsLeft NOTIFY learnChanged)
    Q_PROPERTY(QVariantList helpModel READ helpModel NOTIFY bindingsChanged)
    Q_PROPERTY(QString lastKey READ lastKey NOTIFY lastKeyChanged)

public:
    enum Action {
        NoAction = 0, Up, Down, Left, Right, Select, Back, Menu, Help,
        PlayPause, Next, Prev, PageUp, PageDown, Top, ActionCount
    };

    explicit Dpad8020(QQuickItem *parent = nullptr);
    ~Dpad8020();

    QRectF focusRect() const { return m_focusRect; }
    bool ringVisible() const { return m_ringVisible; }
    QString mode() const { return m_mode; }
    QStringList menuModel() const { return m_menuLabels; }
    int menuIndex() const { return m_menuIndex; }
    QString learnPrompt() const;
    int learnSecondsLeft() const { return m_learnSecondsLeft; }
    QVariantList helpModel() const;
    QString lastKey() const { return m_lastKey; }

    Q_INVOKABLE void startLearning();
    Q_INVOKABLE void closeOverlay();
    Q_INVOKABLE void resetBindings();

signals:
    void focusRectChanged();
    void ringVisibleChanged();
    void modeChanged();
    void menuChanged();
    void learnChanged();
    void bindingsChanged();
    void lastKeyChanged();
    void toast(const QString &message);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    // keys
    bool handleKey(QKeyEvent *ev, bool press);
    bool handleHelpKey(QKeyEvent *ev, bool press);
    Action actionFor(int key) const;
    void loadBindings();
    void saveBindings();
    void setDefaultBindings();
    void bind(Action a, int key);

    // navigation
    QList<QQuickItem *> candidates(QHash<QQuickItem *, QRectF> *rects);
    void collect(QQuickItem *item, const QRectF &clip, QList<QQuickItem *> &out,
                 QHash<QQuickItem *, QRectF> &rects);
    bool isCandidate(QQuickItem *item) const;
    QQuickItem *topmostAcceptingAt(QQuickItem *item, const QPointF &scenePt) const;
    void move(Action dir);
    void setFocusItem(QQuickItem *item);
    void refreshRing();
    void showRing(bool on);
    void ensureVisible(QQuickItem *item);
    QQuickItem *flickableFor(QQuickItem *item) const;
    QQuickItem *mainFlickable() const;
    bool scrollBy(QQuickItem *flick, qreal dy);
    void scrollToTop();

    // activation
    void tapFocused();
    void longPressFocused();
    void sendMouse(QEvent::Type type, const QPointF &scenePt);
    QQuickItem *sliderFor(QQuickItem *item) const;
    void nudgeSlider(QQuickItem *slider, int direction);
    bool isTextInput(QQuickItem *item) const;
    bool back();
    bool closeOpenContextMenu();

    // pulley menus
    void openMenu();
    void finishOpenMenu();
    void activateMenuItem();

    // media (through the app's own in-process MPRIS object)
    void media(const char *signal);

    // learning
    void learnKey(int key);
    void learnTick();

    // helpers
    QObject *rootObject() const;
    static bool qmlTypeIs(const QObject *obj, const char *prefix);
    static void emitClicked(QObject *obj);
    static bool invokeLoose(QObject *obj, const char *method);
    void setMode(const QString &m);

    QPointer<QQuickWindow> m_window;
    QPointer<QQuickItem> m_focus;
    QRectF m_focusRect;
    bool m_ringVisible = false;
    bool m_synthesizing = false;
    QString m_mode = QStringLiteral("nav");
    QString m_lastKey;

    QHash<int, int> m_keyToAction;          // Qt key -> Action
    QTimer m_refresh;                       // keeps the ring glued to moving content
    QTimer m_selectHold;                    // Select held -> long press
    bool m_selectLongFired = false;
    QTimer m_helpHold;                      // Help held -> learn keys
    bool m_helpLongFired = false;

    // pulley menu overlay
    QPointer<QQuickItem> m_menuFlick;
    qreal m_menuSavedY = 0;
    QList<QPointer<QQuickItem> > m_menuItems;
    QStringList m_menuLabels;
    int m_menuIndex = 0;

    // learning
    int m_learnStep = -1;
    int m_learnSecondsLeft = 0;
    QTimer m_learnTimer;

    QPointer<QObject> m_mpris;
};

#endif // DPAD8020_H
