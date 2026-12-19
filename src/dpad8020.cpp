// fintube8020 — see dpad8020.h for the overview.
#include "dpad8020.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QKeySequence>
#include <QMetaMethod>
#include <QMouseEvent>
#include <QQuickView>
#include <QQuickWindow>
#include <QSettings>
#include <QVariantMap>
#include <QtQml>
#include <algorithm>

// ---------------------------------------------------------------------------------------------
// Self-registration: runs as soon as QGuiApplication exists, before any QML is loaded, so the
// patched app's main() stays untouched.
static void registerDpad8020()
{
    qmlRegisterType<Dpad8020>("Dpad8020Native", 1, 0, "Dpad8020");
}
Q_COREAPP_STARTUP_FUNCTION(registerDpad8020)

namespace {

const int kSelectHoldMs = 550;   // Select held this long = long-press (context menu)
const int kHelpHoldMs = 1500;    // Help held this long = re-learn keys
const int kLearnSeconds = 10;    // per prompt; silence keeps the old binding

struct ActionInfo { Dpad8020::Action action; const char *id; const char *label; };
const ActionInfo kActions[] = {
    { Dpad8020::Up,        "up",        "Move up" },
    { Dpad8020::Down,      "down",      "Move down" },
    { Dpad8020::Left,      "left",      "Move left / seek back" },
    { Dpad8020::Right,     "right",     "Move right / seek forward" },
    { Dpad8020::Select,    "select",    "Tap (hold: long-press menu)" },
    { Dpad8020::Back,      "back",      "Back / close" },
    { Dpad8020::Menu,      "menu",      "Page menu (pulley)" },
    { Dpad8020::Help,      "help",      "This help (hold: re-learn keys)" },
    { Dpad8020::PlayPause, "playpause", "Play / pause" },
    { Dpad8020::Next,      "next",      "Next track" },
    { Dpad8020::Prev,      "prev",      "Previous track" },
    { Dpad8020::PageUp,    "pageup",    "Scroll a page up" },
    { Dpad8020::PageDown,  "pagedown",  "Scroll a page down" },
    { Dpad8020::Top,       "top",       "Jump to top" },
};

// The keys the learn wizard asks for, in order. The rest (number-key shortcuts) keep defaults.
const Dpad8020::Action kLearnOrder[] = {
    Dpad8020::Up, Dpad8020::Down, Dpad8020::Left, Dpad8020::Right,
    Dpad8020::Select, Dpad8020::Back, Dpad8020::Menu, Dpad8020::Help
};
const int kLearnCount = int(sizeof(kLearnOrder) / sizeof(kLearnOrder[0]));

const ActionInfo *infoFor(Dpad8020::Action a)
{
    for (const ActionInfo &i : kActions)
        if (i.action == a)
            return &i;
    return nullptr;
}

QString keyName(int key)
{
    const QString s = QKeySequence(key).toString(QKeySequence::NativeText);
    return s.isEmpty() ? QStringLiteral("key %1").arg(key) : s;
}

QString settingsPath()
{
    return QDir::homePath() + QStringLiteral("/.config/fintube8020/keys.ini");
}

bool nearlySame(const QRectF &a, const QRectF &b, qreal tol)
{
    return qAbs(a.left() - b.left()) <= tol && qAbs(a.top() - b.top()) <= tol
        && qAbs(a.right() - b.right()) <= tol && qAbs(a.bottom() - b.bottom()) <= tol;
}

// QQuickItem::isAncestorOf arrived in Qt 5.7; Sailfish is on 5.6, so walk the chain ourselves.
bool isAncestor(const QQuickItem *anc, const QQuickItem *desc)
{
    if (!anc || !desc)
        return false;
    for (const QQuickItem *p = desc->parentItem(); p; p = p->parentItem())
        if (p == anc)
            return true;
    return false;
}

} // namespace

// ---------------------------------------------------------------------------------------------

Dpad8020::Dpad8020(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, false);
    setAcceptedMouseButtons(Qt::NoButton);   // never steals touches
    setZ(100000);

    m_refresh.setInterval(120);
    connect(&m_refresh, &QTimer::timeout, this, &Dpad8020::refreshRing);

    m_selectHold.setSingleShot(true);
    m_selectHold.setInterval(kSelectHoldMs);
    connect(&m_selectHold, &QTimer::timeout, this, [this]() {
        m_selectLongFired = true;
        longPressFocused();
    });

    m_helpHold.setSingleShot(true);
    m_helpHold.setInterval(kHelpHoldMs);
    connect(&m_helpHold, &QTimer::timeout, this, [this]() {
        m_helpLongFired = true;
        startLearning();
    });

    m_learnTimer.setInterval(1000);
    connect(&m_learnTimer, &QTimer::timeout, this, &Dpad8020::learnTick);

    loadBindings();
}

Dpad8020::~Dpad8020()
{
    if (m_window)
        m_window->removeEventFilter(this);
}

void Dpad8020::itemChange(ItemChange change, const ItemChangeData &value)
{
    if (change == ItemSceneChange) {
        if (m_window)
            m_window->removeEventFilter(this);
        m_window = value.window;
        if (m_window) {
            m_window->installEventFilter(this);
            // Sit on top of everything (page stack, docked panels, menus) and cover the window,
            // so the ring can be drawn anywhere. Done on the next turn of the event loop: the
            // QML engine is still building the tree right now.
            QTimer::singleShot(0, this, [this]() {
                if (!m_window)
                    return;
                QQuickItem *top = m_window->contentItem();
                if (parentItem() != top)
                    setParentItem(top);
                setPosition(QPointF(0, 0));
                setSize(QSizeF(m_window->width(), m_window->height()));
                connect(m_window.data(), &QWindow::widthChanged, this,
                        [this](int w) { setWidth(w); });
                connect(m_window.data(), &QWindow::heightChanged, this,
                        [this](int h) { setHeight(h); });
                // First run: nobody has told us what this phone's keys send yet.
                QSettings s(settingsPath(), QSettings::IniFormat);
                if (!s.value(QStringLiteral("configured"), false).toBool())
                    QTimer::singleShot(1500, this, &Dpad8020::startLearning);
            });
        }
    }
    QQuickItem::itemChange(change, value);
}

// ------------------------------------------------------------------------------- key bindings

void Dpad8020::setDefaultBindings()
{
    m_keyToAction.clear();
    // Arrow keys / OK are what Sailfish keypad devices normally report; the learn wizard fixes
    // anything the Callback does differently.
    bind(Up, Qt::Key_Up);
    bind(Down, Qt::Key_Down);
    bind(Left, Qt::Key_Left);
    bind(Right, Qt::Key_Right);
    bind(Select, Qt::Key_Select);
    bind(Select, Qt::Key_Return);
    bind(Select, Qt::Key_Enter);
    bind(Back, Qt::Key_Back);
    bind(Back, Qt::Key_Escape);
    bind(Menu, Qt::Key_Menu);
    bind(Menu, Qt::Key_Context1);
    bind(Menu, Qt::Key_Asterisk);
    bind(Help, Qt::Key_NumberSign);
    bind(PlayPause, Qt::Key_5);
    bind(Prev, Qt::Key_4);
    bind(Next, Qt::Key_6);
    bind(PageUp, Qt::Key_2);
    bind(PageDown, Qt::Key_8);
    bind(Top, Qt::Key_1);
}

void Dpad8020::bind(Action a, int key)
{
    m_keyToAction.insert(key, int(a));
}

Dpad8020::Action Dpad8020::actionFor(int key) const
{
    return Action(m_keyToAction.value(key, int(NoAction)));
}

void Dpad8020::loadBindings()
{
    setDefaultBindings();
    QSettings s(settingsPath(), QSettings::IniFormat);
    s.beginGroup(QStringLiteral("keys"));
    const QStringList ids = s.childKeys();
    if (!ids.isEmpty()) {
        m_keyToAction.clear();
        for (const ActionInfo &i : kActions) {
            const QStringList keys = s.value(QLatin1String(i.id)).toString()
                                         .split(QLatin1Char(','), QString::SkipEmptyParts);
            for (const QString &k : keys) {
                bool ok = false;
                const int code = k.trimmed().toInt(&ok, 0);
                if (ok)
                    bind(i.action, code);
            }
        }
    }
    s.endGroup();
    emit bindingsChanged();
}

void Dpad8020::saveBindings()
{
    QDir().mkpath(QFileInfo(settingsPath()).absolutePath());
    QSettings s(settingsPath(), QSettings::IniFormat);
    s.setValue(QStringLiteral("configured"), true);
    s.beginGroup(QStringLiteral("keys"));
    s.remove(QString());
    for (const ActionInfo &i : kActions) {
        QStringList keys;
        for (auto it = m_keyToAction.constBegin(); it != m_keyToAction.constEnd(); ++it)
            if (it.value() == int(i.action))
                keys << QStringLiteral("0x%1").arg(it.key(), 0, 16);
        s.setValue(QLatin1String(i.id), keys.join(QLatin1Char(',')));
    }
    s.endGroup();
    s.sync();
    emit bindingsChanged();
}

void Dpad8020::resetBindings()
{
    setDefaultBindings();
    saveBindings();
    emit toast(tr("Keys reset to defaults"));
}

QVariantList Dpad8020::helpModel() const
{
    QVariantList out;
    for (const ActionInfo &i : kActions) {
        QStringList names;
        for (auto it = m_keyToAction.constBegin(); it != m_keyToAction.constEnd(); ++it)
            if (it.value() == int(i.action))
                names << keyName(it.key());
        if (names.isEmpty())
            continue;
        names.sort();
        QVariantMap row;
        row.insert(QStringLiteral("keys"), names.join(QStringLiteral(" / ")));
        row.insert(QStringLiteral("label"), QString::fromLatin1(i.label));
        out << row;
    }
    return out;
}

// --------------------------------------------------------------------------------- key events

bool Dpad8020::eventFilter(QObject *watched, QEvent *event)
{
    Q_UNUSED(watched)
    switch (event->type()) {
    case QEvent::KeyPress:
    case QEvent::KeyRelease: {
        QKeyEvent *ke = static_cast<QKeyEvent *>(event);
        return handleKey(ke, event->type() == QEvent::KeyPress);
    }
    case QEvent::MouseButtonPress:
    case QEvent::TouchBegin:
        // A real finger on the glass: get out of the way until the next key press.
        if (!m_synthesizing && m_ringVisible && m_mode == QLatin1String("nav"))
            showRing(false);
        break;
    default:
        break;
    }
    return false;
}

bool Dpad8020::handleKey(QKeyEvent *ev, bool press)
{
    const int key = ev->key();
    if (press && !ev->isAutoRepeat()) {
        m_lastKey = QStringLiteral("%1 (0x%2)").arg(keyName(key)).arg(key, 0, 16);
        emit lastKeyChanged();
    }

    // Learning swallows everything: the whole point is that bindings may be wrong.
    if (m_mode == QLatin1String("learn")) {
        if (press && !ev->isAutoRepeat())
            learnKey(key);
        return true;
    }

    const Action a = actionFor(key);
    if (a == NoAction)
        return false;

    // Overlays (pulley menu list, help) own the keys while open.
    if (m_mode == QLatin1String("menu")) {
        if (!press)
            return true;
        if (a == Up || a == Down) {
            const int n = m_menuLabels.size();
            if (n > 0) {
                m_menuIndex = (m_menuIndex + (a == Down ? 1 : n - 1)) % n;
                emit menuChanged();
            }
        } else if (a == Select && !ev->isAutoRepeat()) {
            activateMenuItem();
        } else if (a == Back || a == Menu) {
            closeOverlay();
        }
        return true;
    }
    if (m_mode == QLatin1String("help")) {
        if (a == Help)
            return handleHelpKey(ev, press);   // tap closes, hold re-learns
        if (press && !ev->isAutoRepeat())
            closeOverlay();
        return true;
    }

    // While typing, the text field keeps the keypad (T9, cursor keys, OK = Enter).
    // Only Up/Down (leave the field) and a non-Backspace Back are ours.
    if (m_window && isTextInput(m_window->activeFocusItem())) {
        const bool ours = a == Up || a == Down || (a == Back && key != Qt::Key_Backspace);
        if (!ours)
            return false;
        if (press) {
            m_window->contentItem()->forceActiveFocus();
            if (a != Back)
                move(a);
        }
        return true;
    }

    switch (a) {
    case Up: case Down: case Left: case Right:
        if (press) {
            QQuickItem *slider = (a == Left || a == Right) ? sliderFor(m_focus) : nullptr;
            if (slider && m_ringVisible)
                nudgeSlider(slider, a == Left ? -1 : 1);
            else
                move(a);
        }
        return true;

    case Select:
        if (ev->isAutoRepeat())
            return true;
        if (press) {
            if (!m_ringVisible || !m_focus) {   // first press just shows where we are
                move(NoAction);
                return true;
            }
            m_selectLongFired = false;
            m_selectHold.start();
        } else if (m_selectHold.isActive()) {
            m_selectHold.stop();
            tapFocused();
        }
        return true;

    case Back:
        if (ev->isAutoRepeat())
            return true;
        // On the root page with nothing to close, let the system have Back.
        return press ? back() : false;

    case Menu:
        if (press && !ev->isAutoRepeat())
            openMenu();
        return true;

    case Help:
        return handleHelpKey(ev, press);

    case PlayPause:
        if (press && !ev->isAutoRepeat()) media("playPauseRequested");
        return true;
    case Next:
        if (press && !ev->isAutoRepeat()) media("nextRequested");
        return true;
    case Prev:
        if (press && !ev->isAutoRepeat()) media("previousRequested");
        return true;
    case PageUp: case PageDown:
        if (press) {
            QQuickItem *f = flickableFor(m_focus);
            if (!f) f = mainFlickable();
            if (f) {
                scrollBy(f, (a == PageDown ? 0.8 : -0.8) * f->height());
                QTimer::singleShot(60, this, [this]() { move(NoAction); });
            }
        }
        return true;
    case Top:
        if (press && !ev->isAutoRepeat())
            scrollToTop();
        return true;
    default:
        return false;
    }
}

bool Dpad8020::handleHelpKey(QKeyEvent *ev, bool press)
{
    if (ev->isAutoRepeat())
        return true;
    if (press) {
        m_helpLongFired = false;
        m_helpHold.start();
    } else if (m_helpHold.isActive()) {
        m_helpHold.stop();
        if (m_mode == QLatin1String("help"))
            closeOverlay();
        else
            setMode(QStringLiteral("help"));
    }
    return true;
}

// --------------------------------------------------------------------------------- navigation

bool Dpad8020::isTextInput(QQuickItem *item) const
{
    if (!item)
        return false;
    if (!item->inherits("QQuickTextInput") && !item->inherits("QQuickTextEdit"))
        return false;
    return !item->property("readOnly").toBool();
}

bool Dpad8020::qmlTypeIs(const QObject *obj, const char *prefix)
{
    // QML types show up as e.g. "MenuItem_QMLTYPE_42"; walk the chain so subclasses match too.
    const int n = int(qstrlen(prefix));
    for (const QMetaObject *mo = obj->metaObject(); mo; mo = mo->superClass()) {
        const char *cls = mo->className();
        if (qstrncmp(cls, prefix, uint(n)) == 0 && (cls[n] == '\0' || cls[n] == '_'))
            return true;
    }
    return false;
}

static bool hasClickedSignal(const QObject *obj)
{
    const QMetaObject *mo = obj->metaObject();
    for (int i = 0; i < mo->methodCount(); ++i) {
        const QMetaMethod m = mo->method(i);
        if (m.methodType() == QMetaMethod::Signal && m.name() == "clicked")
            return true;
    }
    return false;
}

bool Dpad8020::isCandidate(QQuickItem *item) const
{
    if (!item->isEnabled())
        return false;
    if (isTextInput(item))
        return true;
    if (qmlTypeIs(item, "MenuItem"))
        return true;
    if (!(item->acceptedMouseButtons() & Qt::LeftButton))
        return false;
    if (item->inherits("QQuickFlickable"))
        return false;
    if (!item->inherits("QQuickMouseArea") && !hasClickedSignal(item))
        return false;
    // Full-screen catchers (dimmers, "tap anywhere to dismiss") are not targets.
    if (m_window) {
        const qreal winArea = qreal(m_window->width()) * m_window->height();
        if (item->width() * item->height() > 0.6 * winArea)
            return false;
    }
    return true;
}

QQuickItem *Dpad8020::topmostAcceptingAt(QQuickItem *item, const QPointF &scenePt) const
{
    // Mirrors how QQuickWindow picks the receiver of a press: deepest, highest-z first.
    if (!item || item == this || !item->isVisible() || !item->isEnabled())
        return nullptr;
    const QPointF lp = item->mapFromScene(scenePt);
    if (item->clip() && !item->contains(lp))
        return nullptr;
    QList<QQuickItem *> kids = item->childItems();
    std::stable_sort(kids.begin(), kids.end(),
                     [](QQuickItem *a, QQuickItem *b) { return a->z() < b->z(); });
    for (int i = kids.size() - 1; i >= 0; --i)
        if (QQuickItem *hit = topmostAcceptingAt(kids.at(i), scenePt))
            return hit;
    if ((item->acceptedMouseButtons() & Qt::LeftButton) && item->contains(lp))
        return item;
    return nullptr;
}

void Dpad8020::collect(QQuickItem *item, const QRectF &clipIn, QList<QQuickItem *> &out,
                       QHash<QQuickItem *, QRectF> &rects)
{
    if (!item || item == this || !item->isVisible() || item->opacity() < 0.05)
        return;
    const QRectF sr = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
    QRectF clip = clipIn;
    if (item->clip())
        clip = clip.intersected(sr);
    if (clip.isEmpty())
        return;

    if (isCandidate(item)) {
        const QRectF vis = sr.intersected(clip);
        if (vis.width() >= 6 && vis.height() >= 6) {
            QQuickItem *hit = m_window ? topmostAcceptingAt(m_window->contentItem(), vis.center())
                                       : nullptr;
            // Reachable if a tap at its centre would land on it, inside it, or on a container
            // that forwards to it (Flickable, ContextMenu).
            if (hit && (hit == item || isAncestor(item, hit) || isAncestor(hit, item))) {
                out << item;
                rects.insert(item, vis);
            }
        }
    }
    const QList<QQuickItem *> kids = item->childItems();
    for (QQuickItem *k : kids)
        collect(k, clip, out, rects);
}

QList<QQuickItem *> Dpad8020::candidates(QHash<QQuickItem *, QRectF> *rectsOut)
{
    QList<QQuickItem *> found;
    QHash<QQuickItem *, QRectF> rects;
    if (!m_window)
        return found;
    collect(m_window->contentItem(), QRectF(0, 0, m_window->width(), m_window->height()),
            found, rects);

    // A Button's inner MouseArea and the Button itself are one target: keep the outer one.
    QList<QQuickItem *> out;
    for (QQuickItem *c : found) {
        bool dup = false;
        for (QQuickItem *o : found) {
            if (o != c && isAncestor(o, c) && nearlySame(rects.value(o), rects.value(c), 6)) {
                dup = true;
                break;
            }
        }
        if (!dup)
            out << c;
    }
    if (rectsOut)
        *rectsOut = rects;
    return out;
}

void Dpad8020::move(Action dir)
{
    QHash<QQuickItem *, QRectF> rects;
    const QList<QQuickItem *> list = candidates(&rects);
    if (list.isEmpty()) {
        setFocusItem(nullptr);
        return;
    }

    const bool haveFocus = m_focus && rects.contains(m_focus.data());
    if (!haveFocus || dir == NoAction || !m_ringVisible) {
        // (Re)enter: keep the old target if it is still on screen, else the first thing in
        // reading order below the page header region.
        QQuickItem *pick = haveFocus ? m_focus.data() : nullptr;
        if (!pick) {
            qreal best = 1e18;
            for (QQuickItem *c : list) {
                const QRectF r = rects.value(c);
                const qreal score = r.top() * 4 + r.left();
                if (score < best) { best = score; pick = c; }
            }
        }
        setFocusItem(pick);
        showRing(true);
        return;
    }

    const QRectF cur = rects.value(m_focus.data());
    const QPointF cc = cur.center();
    QQuickItem *best = nullptr;
    qreal bestScore = 1e18;
    for (QQuickItem *c : list) {
        if (c == m_focus.data())
            continue;
        const QRectF r = rects.value(c);
        const QPointF rc = r.center();
        qreal primary = 0, gap = 0;
        switch (dir) {
        case Down:
            primary = rc.y() - cc.y();
            if (r.top() < cur.top() + 2 || primary <= 2) continue;
            gap = qMax<qreal>(0, qMax(r.left() - cur.right(), cur.left() - r.right()));
            break;
        case Up:
            primary = cc.y() - rc.y();
            if (r.bottom() > cur.bottom() - 2 || primary <= 2) continue;
            gap = qMax<qreal>(0, qMax(r.left() - cur.right(), cur.left() - r.right()));
            break;
        case Right:
            primary = rc.x() - cc.x();
            if (r.left() < cur.left() + 2 || primary <= 2) continue;
            gap = qMax<qreal>(0, qMax(r.top() - cur.bottom(), cur.top() - r.bottom()));
            break;
        case Left:
            primary = cc.x() - rc.x();
            if (r.right() > cur.right() - 2 || primary <= 2) continue;
            gap = qMax<qreal>(0, qMax(r.top() - cur.bottom(), cur.top() - r.bottom()));
            break;
        default:
            continue;
        }
        // Prefer things in the same column/row; distance breaks ties.
        const qreal score = primary + gap * 3 + (gap > 0 ? 40 : 0);
        if (score < bestScore) { bestScore = score; best = c; }
    }

    if (best) {
        setFocusItem(best);
        ensureVisible(best);
        return;
    }

    // Nothing further that way on screen: scroll, then look again once lists have refilled.
    if (dir == Up || dir == Down) {
        QQuickItem *f = flickableFor(m_focus);
        if (!f) f = mainFlickable();
        if (f && scrollBy(f, (dir == Down ? 0.6 : -0.6) * f->height())) {
            QPointer<QQuickItem> before = m_focus;
            QTimer::singleShot(70, this, [this, dir, before]() {
                if (m_focus == before)
                    move(dir);
            });
        }
    }
}

void Dpad8020::setFocusItem(QQuickItem *item)
{
    m_focus = item;
    refreshRing();
}

void Dpad8020::showRing(bool on)
{
    if (m_ringVisible == on)
        return;
    m_ringVisible = on;
    if (on) m_refresh.start(); else m_refresh.stop();
    emit ringVisibleChanged();
}

void Dpad8020::refreshRing()
{
    QRectF r;
    if (m_focus && m_focus->isVisible() && m_window) {
        QRectF sr = m_focus->mapRectToScene(QRectF(0, 0, m_focus->width(), m_focus->height()));
        // Clip to the nearest clipping ancestor so the ring never sits over a header.
        for (QQuickItem *p = m_focus->parentItem(); p; p = p->parentItem())
            if (p->clip())
                sr = sr.intersected(p->mapRectToScene(QRectF(0, 0, p->width(), p->height())));
        r = mapRectFromScene(sr);
    }
    if (r != m_focusRect) {
        m_focusRect = r;
        emit focusRectChanged();
    }
}

QQuickItem *Dpad8020::flickableFor(QQuickItem *item) const
{
    for (QQuickItem *p = item ? item->parentItem() : nullptr; p; p = p->parentItem()) {
        if (p->inherits("QQuickFlickable")) {
            const qreal ch = p->property("contentHeight").toReal();
            if (ch > p->height() + 1)
                return p;
        }
    }
    return nullptr;
}

QQuickItem *Dpad8020::mainFlickable() const
{
    // The biggest visible vertical scroller on screen — usually the current page's list.
    if (!m_window)
        return nullptr;
    QQuickItem *best = nullptr;
    qreal bestArea = 0;
    QList<QQuickItem *> stack;
    stack << m_window->contentItem();
    while (!stack.isEmpty()) {
        QQuickItem *it = stack.takeLast();
        if (!it || it == this || !it->isVisible())
            continue;
        if (it->inherits("QQuickFlickable")) {
            const QRectF sr = it->mapRectToScene(QRectF(0, 0, it->width(), it->height()))
                                  .intersected(QRectF(0, 0, m_window->width(), m_window->height()));
            const qreal area = sr.width() * sr.height();
            if (area > bestArea && it->property("contentHeight").toReal() > it->height() + 1) {
                bestArea = area;
                best = it;
            }
        }
        stack << it->childItems();
    }
    return best;
}

bool Dpad8020::scrollBy(QQuickItem *f, qreal dy)
{
    const qreal originY = f->property("originY").toReal();
    const qreal maxY = originY + qMax<qreal>(0, f->property("contentHeight").toReal() - f->height());
    const qreal y0 = f->property("contentY").toReal();
    const qreal y1 = qBound(originY, y0 + dy, maxY);
    if (qFuzzyCompare(y0 + 1, y1 + 1))
        return false;
    f->setProperty("contentY", y1);
    return true;
}

void Dpad8020::scrollToTop()
{
    QQuickItem *f = flickableFor(m_focus);
    if (!f) f = mainFlickable();
    if (!f)
        return;
    f->setProperty("contentY", f->property("originY"));
    m_focus = nullptr;
    QTimer::singleShot(60, this, [this]() { move(NoAction); });
}

void Dpad8020::ensureVisible(QQuickItem *item)
{
    QQuickItem *f = flickableFor(item);
    if (!f)
        return;
    const QRectF vr = f->mapRectToScene(QRectF(0, 0, f->width(), f->height()));
    const QRectF r = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
    const qreal margin = qMin<qreal>(vr.height() * 0.15, r.height());
    if (r.top() < vr.top() + margin)
        scrollBy(f, r.top() - (vr.top() + margin));
    else if (r.bottom() > vr.bottom() - margin)
        scrollBy(f, r.bottom() - (vr.bottom() - margin));
    refreshRing();
}

// --------------------------------------------------------------------------------- activation

void Dpad8020::sendMouse(QEvent::Type type, const QPointF &scenePt)
{
    if (!m_window)
        return;
    const QPointF global = m_window->mapToGlobal(scenePt.toPoint());
    const Qt::MouseButton button = type == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton;
    const Qt::MouseButtons buttons = type == QEvent::MouseButtonRelease ? Qt::NoButton
                                                                         : Qt::LeftButton;
    QMouseEvent ev(type, scenePt, scenePt, global, button, buttons, Qt::NoModifier);
    m_synthesizing = true;
    QCoreApplication::sendEvent(m_window, &ev);
    m_synthesizing = false;
}

void Dpad8020::tapFocused()
{
    refreshRing();
    if (!m_focus || m_focusRect.isEmpty())
        return;
    const QPointF p = mapToScene(m_focusRect.center());
    if (isTextInput(m_focus)) {
        m_focus->forceActiveFocus();
        QGuiApplication::inputMethod()->show();
        return;
    }
    sendMouse(QEvent::MouseButtonPress, p);
    QPointer<QQuickItem> target = m_focus;
    QTimer::singleShot(40, this, [this, p, target]() {
        sendMouse(QEvent::MouseButtonRelease, p);
        // Pages usually change after a tap; re-anchor once the new one has laid out.
        QTimer::singleShot(450, this, [this]() {
            if (!m_focus || !m_focus->isVisible())
                move(NoAction);
            else
                refreshRing();
        });
    });
}

void Dpad8020::longPressFocused()
{
    refreshRing();
    if (!m_focus || m_focusRect.isEmpty())
        return;
    const QPointF p = mapToScene(m_focusRect.center());
    sendMouse(QEvent::MouseButtonPress, p);
    // Silica opens context menus at ~800 ms of holding.
    QTimer::singleShot(900, this, [this, p]() {
        sendMouse(QEvent::MouseButtonRelease, p);
        QTimer::singleShot(350, this, [this]() {
            // Jump into the menu that just opened, if any.
            QHash<QQuickItem *, QRectF> rects;
            const QList<QQuickItem *> list = candidates(&rects);
            QQuickItem *first = nullptr;
            for (QQuickItem *c : list)
                if (qmlTypeIs(c, "MenuItem") && (!first || rects.value(c).top() < rects.value(first).top()))
                    first = c;
            if (first) {
                setFocusItem(first);
                ensureVisible(first);
            }
        });
    });
}

QQuickItem *Dpad8020::sliderFor(QQuickItem *item) const
{
    // Silica Slider (and lookalikes): has value + minimumValue + maximumValue.
    int depth = 0;
    for (QQuickItem *p = item; p && depth < 4; p = p->parentItem(), ++depth) {
        if (p->property("maximumValue").isValid() && p->property("minimumValue").isValid()
            && p->property("value").isValid())
            return p;
    }
    return nullptr;
}

void Dpad8020::nudgeSlider(QQuickItem *slider, int direction)
{
    // Drag the handle with real pointer events, so the app's own "released → seek" logic runs.
    const qreal minV = slider->property("minimumValue").toReal();
    const qreal maxV = slider->property("maximumValue").toReal();
    const qreal val = slider->property("value").toReal();
    if (maxV <= minV)
        return;
    qreal left = slider->property("leftMargin").toReal();
    qreal right = slider->property("rightMargin").toReal();
    const qreal track = slider->width() - left - right;
    if (track <= 10) { left = 0; right = 0; }
    const qreal usable = slider->width() - left - right;
    const qreal f = (val - minV) / (maxV - minV);
    const qreal y = slider->height() * 0.4;
    const QPointF from = slider->mapToScene(QPointF(left + f * usable, y));
    const QPointF to = from + QPointF(direction * usable * 0.05, 0);
    sendMouse(QEvent::MouseButtonPress, from);
    sendMouse(QEvent::MouseMove, from + (to - from) * 0.5);
    sendMouse(QEvent::MouseMove, to);
    sendMouse(QEvent::MouseButtonRelease, to);
    refreshRing();
}

QObject *Dpad8020::rootObject() const
{
    if (QQuickView *v = qobject_cast<QQuickView *>(m_window.data()))
        return v->rootObject();
    return nullptr;
}

bool Dpad8020::invokeLoose(QObject *obj, const char *method)
{
    // QML functions are invokable with QVariant args; pass "undefined" for optional ones.
    if (!obj)
        return false;
    if (QMetaObject::invokeMethod(obj, method))
        return true;
    if (QMetaObject::invokeMethod(obj, method, Q_ARG(QVariant, QVariant())))
        return true;
    return QMetaObject::invokeMethod(obj, method, Q_ARG(QVariant, QVariant()),
                                     Q_ARG(QVariant, QVariant()));
}

bool Dpad8020::closeOpenContextMenu()
{
    if (!m_window)
        return false;
    QList<QQuickItem *> stack;
    stack << m_window->contentItem();
    while (!stack.isEmpty()) {
        QQuickItem *it = stack.takeLast();
        if (!it || it == this || !it->isVisible())
            continue;
        if (qmlTypeIs(it, "ContextMenu") && it->property("active").toBool()) {
            invokeLoose(it, "close");
            return true;
        }
        stack << it->childItems();
    }
    return false;
}

bool Dpad8020::back()
{
    if (closeOpenContextMenu())
        return true;
    QObject *root = rootObject();
    QObject *ps = root ? root->property("pageStack").value<QObject *>() : nullptr;
    if (!ps)
        return false;
    if (ps->property("busy").toBool())
        return true;                    // mid-animation: swallow, don't double-pop
    if (ps->property("depth").toInt() <= 1)
        return false;
    QObject *page = ps->property("currentPage").value<QObject *>();
    if (page && page->property("backNavigation").isValid()
        && !page->property("backNavigation").toBool())
        return true;
    if (!invokeLoose(ps, "navigateBack"))
        invokeLoose(ps, "pop");
    m_focus = nullptr;
    QTimer::singleShot(500, this, [this]() { if (m_ringVisible) move(NoAction); });
    return true;
}

// ------------------------------------------------------------------------------- pulley menus

void Dpad8020::openMenu()
{
    // Find the page's pulley: the biggest visible Flickable that has a PullDownMenu/PushUpMenu.
    if (!m_window)
        return;
    QQuickItem *flick = nullptr;
    qreal bestArea = 0;
    QList<QQuickItem *> stack;
    stack << m_window->contentItem();
    while (!stack.isEmpty()) {
        QQuickItem *it = stack.takeLast();
        if (!it || it == this || !it->isVisible())
            continue;
        if (it->inherits("QQuickFlickable")
            && (it->property("pullDownMenu").value<QObject *>()
                || it->property("pushUpMenu").value<QObject *>())) {
            const qreal area = it->width() * it->height();
            if (area > bestArea) { bestArea = area; flick = it; }
        }
        stack << it->childItems();
    }
    if (!flick) {
        emit toast(tr("No menu on this page"));
        return;
    }
    // Menu entries are only "visible" (as Qt sees it) while the pulley is revealed, and many
    // apps hide entries conditionally — so peek: reveal it for a moment, read, put it back.
    m_menuFlick = flick;
    m_menuSavedY = flick->property("contentY").toReal();
    QQuickItem *pull = qobject_cast<QQuickItem *>(flick->property("pullDownMenu").value<QObject *>());
    if (pull)
        flick->setProperty("contentY", flick->property("originY").toReal() - pull->height());
    QTimer::singleShot(80, this, &Dpad8020::finishOpenMenu);
}

void Dpad8020::finishOpenMenu()
{
    QQuickItem *flick = m_menuFlick;
    m_menuItems.clear();
    m_menuLabels.clear();
    if (!flick)
        return;
    const char *props[] = { "pullDownMenu", "pushUpMenu" };
    for (const char *prop : props) {
        QQuickItem *menu = qobject_cast<QQuickItem *>(flick->property(prop).value<QObject *>());
        if (!menu)
            continue;
        QList<QQuickItem *> found;
        QList<QQuickItem *> stack;
        stack << menu;
        while (!stack.isEmpty()) {
            QQuickItem *it = stack.takeFirst();
            if (qmlTypeIs(it, "MenuItem")) {
                found << it;
                continue;
            }
            stack << it->childItems();
        }
        // Pull-down menus list bottom-up on screen; show them top-down like a normal list.
        std::stable_sort(found.begin(), found.end(), [](QQuickItem *a, QQuickItem *b) {
            return a->mapToScene(QPointF()).y() < b->mapToScene(QPointF()).y();
        });
        const bool anyVisible = std::any_of(found.begin(), found.end(),
                                            [](QQuickItem *i) { return i->isVisible(); });
        for (QQuickItem *it : found) {
            if (anyVisible && !it->isVisible())
                continue;               // hidden by the app (visible: false)
            if (!it->isEnabled() || it->height() <= 0)
                continue;
            const QString text = it->property("text").toString();
            if (text.isEmpty())
                continue;
            m_menuItems << it;
            m_menuLabels << text;
        }
    }
    flick->setProperty("contentY", m_menuSavedY);
    if (m_menuItems.isEmpty()) {
        emit toast(tr("No menu on this page"));
        return;
    }
    m_menuIndex = 0;
    emit menuChanged();
    setMode(QStringLiteral("menu"));
}

void Dpad8020::emitClicked(QObject *obj)
{
    const QMetaObject *mo = obj->metaObject();
    for (int i = 0; i < mo->methodCount(); ++i) {
        const QMetaMethod m = mo->method(i);
        if (m.methodType() != QMetaMethod::Signal || m.name() != "clicked")
            continue;
        if (m.parameterCount() == 0) {
            m.invoke(obj, Qt::DirectConnection);
            return;
        }
        if (m.parameterCount() == 1) {
            if (m.parameterType(0) == QMetaType::QVariant)
                m.invoke(obj, Qt::DirectConnection, Q_ARG(QVariant, QVariant()));
            else {
                // e.g. MouseArea's clicked(QQuickMouseEvent*): hand it a null pointer.
                void *nothing = nullptr;
                const QByteArray type = m.parameterTypes().at(0);
                m.invoke(obj, Qt::DirectConnection, QGenericArgument(type.constData(), &nothing));
            }
            return;
        }
    }
}

void Dpad8020::activateMenuItem()
{
    if (m_menuIndex < 0 || m_menuIndex >= m_menuItems.size())
        return;
    QPointer<QQuickItem> item = m_menuItems.at(m_menuIndex);
    closeOverlay();
    if (item)
        emitClicked(item);
    m_focus = nullptr;
    QTimer::singleShot(450, this, [this]() { move(NoAction); });
}

// -------------------------------------------------------------------------------------- media

void Dpad8020::media(const char *signal)
{
    // The app's own Amber.Mpris player object: emitting its "…Requested" signals runs exactly
    // the handlers the lock screen and headset buttons use.
    if (!m_mpris) {
        QObject *root = rootObject();
        if (root) {
            const QByteArray sig = QByteArray(signal) + "()";
            const QList<QObject *> all = root->findChildren<QObject *>();
            for (QObject *o : all) {
                if (o->metaObject()->indexOfSignal("playPauseRequested()") >= 0
                    && o->metaObject()->indexOfSignal(sig.constData()) >= 0) {
                    m_mpris = o;
                    break;
                }
            }
        }
    }
    if (!m_mpris) {
        emit toast(tr("Nothing playing"));
        return;
    }
    QMetaObject::invokeMethod(m_mpris, signal);
}

// ----------------------------------------------------------------------------------- learning

QString Dpad8020::learnPrompt() const
{
    if (m_learnStep < 0 || m_learnStep >= kLearnCount)
        return QString();
    const ActionInfo *i = infoFor(kLearnOrder[m_learnStep]);
    return i ? QString::fromLatin1(i->label) : QString();
}

void Dpad8020::startLearning()
{
    m_learnStep = 0;
    m_learnSecondsLeft = kLearnSeconds;
    m_learnTimer.start();
    setMode(QStringLiteral("learn"));
    emit learnChanged();
}

void Dpad8020::learnKey(int key)
{
    if (m_learnStep < 0 || m_learnStep >= kLearnCount)
        return;
    const Action a = kLearnOrder[m_learnStep];
    // One key, one job: take it away from whatever had it, and make it this action's only key.
    m_keyToAction.remove(key);
    for (auto it = m_keyToAction.begin(); it != m_keyToAction.end();) {
        if (it.value() == int(a)) it = m_keyToAction.erase(it); else ++it;
    }
    bind(a, key);
    ++m_learnStep;
    m_learnSecondsLeft = kLearnSeconds;
    emit learnChanged();
    if (m_learnStep >= kLearnCount) {
        m_learnTimer.stop();
        saveBindings();
        setMode(QStringLiteral("nav"));
        emit toast(tr("Keys saved. Hold Help to redo."));
    }
}

void Dpad8020::learnTick()
{
    if (--m_learnSecondsLeft > 0) {
        emit learnChanged();
        return;
    }
    // Silence: keep the existing binding for this step and move on.
    ++m_learnStep;
    m_learnSecondsLeft = kLearnSeconds;
    emit learnChanged();
    if (m_learnStep >= kLearnCount) {
        m_learnTimer.stop();
        saveBindings();
        setMode(QStringLiteral("nav"));
    }
}

// -------------------------------------------------------------------------------------- misc

void Dpad8020::setMode(const QString &m)
{
    if (m_mode == m)
        return;
    m_mode = m;
    emit modeChanged();
}

void Dpad8020::closeOverlay()
{
    if (m_mode == QLatin1String("learn")) {
        m_learnTimer.stop();
        saveBindings();
    }
    m_menuItems.clear();
    m_menuLabels.clear();
    emit menuChanged();
    setMode(QStringLiteral("nav"));
}
