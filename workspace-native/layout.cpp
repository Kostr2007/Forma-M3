#include "layout.hpp"
#include "bridge.hpp"

#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QPointer>
#include <cmath>
#include <utility>

namespace {
const QString equal = QStringLiteral("split");
const QString wide = QStringLiteral("main");
const QString single = QStringLiteral("single");
const QString restore = QStringLiteral("restore");
const QString freeMode = QStringLiteral("float");
const QString disconnected = QStringLiteral("Нет связи с i3");
const QString stale = QStringLiteral("Рабочий стол изменился. Выберите раскладку заново.");
constexpr int treeDepthLimit = 96;
constexpr int minimumBranchWidth = 100;
constexpr double seamTolerancePixels = 2.5;

qint64 id(const QJsonObject &node)
{
    return node.value("id").toInteger();
}

QRect bounds(const QJsonObject &node)
{
    const auto rect = node.value("rect").toObject();
    return {rect.value("x").toInt(), rect.value("y").toInt(),
            rect.value("width").toInt(), rect.value("height").toInt()};
}

bool focusedPath(const QJsonObject &node, QList<QJsonObject> &path, int depth = 0)
{
    if (depth >= treeDepthLimit)
        return false;
    path.append(node);
    if (node.value("focused").toBool() && node.value("window").toInteger() > 0)
        return true;
    for (const char *key : {"nodes", "floating_nodes"}) {
        const auto children = node.value(key).toArray();
        for (const auto &child : children) {
            if (focusedPath(child.toObject(), path, depth + 1))
                return true;
        }
    }
    path.removeLast();
    return false;
}

bool otherFullscreen(const QJsonObject &node, qint64 targetId, int depth = 0)
{
    if (depth >= treeDepthLimit)
        return true;
    const auto type = node.value("type").toString();
    if ((type == u"con" || type == u"floating_con") && id(node) != targetId &&
        node.value("fullscreen_mode").toInt() > 0)
        return true;
    for (const char *key : {"nodes", "floating_nodes"}) {
        const auto children = node.value(key).toArray();
        for (const auto &child : children) {
            if (otherFullscreen(child.toObject(), targetId, depth + 1))
                return true;
        }
    }
    return false;
}

QRect visibleWindows(const QJsonObject &node, int depth = 0)
{
    if (depth >= treeDepthLimit)
        return {};
    if (node.value("window").toInteger() > 0)
        return bounds(node);
    const auto children = node.value("nodes").toArray();
    const auto layout = node.value("layout").toString();
    if (layout == u"stacked" || layout == u"tabbed") {
        const auto focusOrder = node.value("focus").toArray();
        if (focusOrder.isEmpty())
            return {};
        const auto topId = focusOrder.first().toInteger();
        for (const auto &child : children) {
            const auto inner = child.toObject();
            if (id(inner) == topId)
                return visibleWindows(inner, depth + 1);
        }
        return {};
    }
    QRect result;
    for (const auto &child : children)
        result = result.united(visibleWindows(child.toObject(), depth + 1));
    return result;
}

int percentage(const QString &mode)
{
    return mode == wide ? 65 : 50;
}

bool isPair(const QString &mode)
{
    return mode == wide || mode == equal;
}

bool acknowledged(const QJsonDocument &reply)
{
    const auto result = reply.array();
    return result.size() == 1 && result.first().toObject().value("success").toBool();
}
}

LayoutController::LayoutController(FormaBridge *bridge)
    : m_bridge(bridge)
{
}

QVariantMap LayoutController::options() const
{
    QVariantMap result;
    for (const auto &mode : {equal, wide, single, restore, freeMode}) {
        const auto reason = unavailable(m_target, mode);
        result.insert(mode, QVariantMap{{"enabled", reason.isEmpty()}, {"reason", reason}});
    }
    return result;
}

QString LayoutController::applied() const
{
    for (const auto &mode : {single, wide, equal}) {
        if (matches(m_target, mode))
            return mode;
    }
    return {};
}

LayoutController::Target LayoutController::snapshot(const QJsonDocument &tree)
{
    Target target;
    const auto root = tree.object();
    if (root.value("type").toString() != u"root" || id(root) <= 0) {
        target.error = disconnected;
        return target;
    }
    target.root = id(root);
    QList<QJsonObject> path;
    if (!focusedPath(root, path))
        return target;
    const auto window = path.last();
    target.window = id(window);
    target.xid = window.value("window").toInteger();
    const auto fullscreenMode = window.value("fullscreen_mode").toInt();
    target.fullscreen = fullscreenMode == 1;
    QJsonObject workspace;
    for (const auto &node : path) {
        const auto type = node.value("type").toString();
        if (type == u"output") {
            target.output = id(node);
            target.outputBounds = bounds(node);
        }
        if (type == u"workspace") {
            workspace = node;
            target.workspace = id(node);
            target.workspaceBounds = bounds(node);
        }
        target.floating |= type == u"floating_con";
    }
    if (workspace.value("name").toString() == u"__i3_scratch" || !target.outputBounds.isValid()) {
        target.error = QStringLiteral("Окно находится вне рабочего стола");
        return target;
    }
    target.blockedFullscreen = fullscreenMode > 1 || otherFullscreen(workspace, target.window);
    for (auto index = path.size() - 2; index >= 0; --index) {
        const auto &node = path.at(index);
        const auto type = node.value("type").toString();
        if (type != u"con" && type != u"workspace")
            break;
        const auto children = node.value("nodes").toArray();
        if (node.value("layout").toString() != u"splith" || children.size() != 2)
            continue;
        const auto left = children.first().toObject();
        const auto right = children.last().toObject();
        target.parent = id(node);
        target.left = id(left);
        target.right = id(right);
        target.share = left.value("percent").toDouble();
        target.pairBounds = bounds(node);
        const auto leftVisible = visibleWindows(left);
        const auto rightVisible = visibleWindows(right);
        target.visibleSeam = leftVisible.isValid() && rightVisible.isValid() &&
            leftVisible.right() < rightVisible.left();
        target.seam = (static_cast<double>(leftVisible.right()) + 1 + rightVisible.left()) / 2;
        break;
    }
    return target;
}

QString LayoutController::unavailable(const Target &target, const QString &mode)
{
    if (mode == freeMode)
        return QStringLiteral("Режим «Свободно» пока недоступен для этой раскладки");
    if (!target.error.isEmpty())
        return target.error;
    if (!target.window || !target.workspace)
        return QStringLiteral("Сначала выберите окно");
    if (target.floating)
        return QStringLiteral("Для плавающего окна раскладка недоступна");
    if (target.blockedFullscreen)
        return QStringLiteral("Сначала выйдите из полноэкранного режима");
    if (mode == restore)
        return target.fullscreen ? QString() : QStringLiteral("Окно уже в раскладке");
    if (mode == single)
        return target.fullscreen ? QStringLiteral("Окно уже развёрнуто") : QString();
    if (!isPair(mode))
        return QStringLiteral("Эта раскладка недоступна");
    if (target.fullscreen)
        return QStringLiteral("Сначала верните остальные окна");
    if (!target.parent || !target.left || !target.right || !target.visibleSeam ||
        !target.pairBounds.isValid() || target.share <= 0.0 || target.share >= 1.0)
        return QStringLiteral("Нужны две видимые соседние плитки по горизонтали");
    const auto currentSeam = target.pairBounds.x() + target.pairBounds.width() * target.share;
    if (std::abs(target.seam - currentSeam) > seamTolerancePixels)
        return QStringLiteral("Не удалось определить точную границу между плитками");
    const auto rightWidth = target.pairBounds.width() * (100 - percentage(mode)) / 100;
    if (rightWidth < minimumBranchWidth)
        return QStringLiteral("Для этой пропорции мало места");
    return {};
}

bool LayoutController::sameWindow(const Target &first, const Target &second)
{
    return first.root == second.root && first.output == second.output &&
        first.workspace == second.workspace && first.window == second.window &&
        first.xid == second.xid && first.window > 0 && first.xid > 0 &&
        first.outputBounds == second.outputBounds && first.workspaceBounds == second.workspaceBounds;
}

bool LayoutController::samePair(const Target &first, const Target &second)
{
    return sameWindow(first, second) && first.parent == second.parent &&
        first.left == second.left && first.right == second.right && first.pairBounds == second.pairBounds;
}

bool LayoutController::matches(const Target &target, const QString &mode)
{
    if (target.window <= 0 || target.floating || target.blockedFullscreen)
        return false;
    if (mode == single)
        return target.fullscreen;
    if (mode == restore)
        return !target.fullscreen;
    if (!isPair(mode) || target.fullscreen || !target.visibleSeam)
        return false;
    const auto proportion = percentage(mode) / 100.0;
    const auto expected = target.pairBounds.x() + target.pairBounds.width() * proportion;
    return std::abs(target.share - proportion) < .001 &&
        std::abs(target.seam - expected) <= seamTolerancePixels;
}

QString LayoutController::command(const Target &target, const QString &mode)
{
    if (isPair(mode))
        return QStringLiteral("[con_id=%1] resize set width %2 ppt").arg(target.left).arg(percentage(mode));
    const auto setting = mode == single ? QStringLiteral("enable") : QStringLiteral("disable");
    return QStringLiteral("[con_id=%1] fullscreen %2").arg(target.window).arg(setting);
}

void LayoutController::query(quint64 revision, std::function<void(Target)> ready)
{
    const QPointer<LayoutController> self(this);
    m_bridge->run(QStringLiteral("get_tree"), {}, [self, revision, ready = std::move(ready)](QJsonDocument tree) {
        if (self && self->m_revision == revision)
            ready(snapshot(tree));
    });
}

void LayoutController::inspect()
{
    if (m_dispatched)
        return;
    const auto revision = ++m_revision;
    m_busy = true;
    m_selected.clear();
    m_feedback.clear();
    emit changed();
    query(revision, [this](Target target) {
        const auto feedback = target.error;
        finish(std::move(target), feedback);
    });
}

void LayoutController::preview(const QString &mode)
{
    if (m_busy)
        return;
    m_feedback = unavailable(m_target, mode);
    m_selected = m_feedback.isEmpty() ? mode : QString();
    emit changed();
}

void LayoutController::apply()
{
    if (m_busy || m_selected.isEmpty())
        return;
    if (m_bridge->busy()) {
        m_feedback = QStringLiteral("Сначала завершите переключение окна");
        emit changed();
        return;
    }
    const auto revision = ++m_revision;
    const auto previewed = m_target;
    const auto mode = m_selected;
    m_busy = true;
    m_feedback.clear();
    emit changed();
    query(revision, [this, revision, previewed, mode](Target current) {
        const auto reason = unavailable(current, mode);
        const bool sameTarget = isPair(mode) ? samePair(previewed, current) : sameWindow(previewed, current);
        if (!sameTarget || !reason.isEmpty() || m_bridge->busy()) {
            m_selected.clear();
            finish(std::move(current), reason.isEmpty() ? stale : reason);
            return;
        }
        if (matches(current, mode)) {
            m_selected.clear();
            finish(std::move(current), QStringLiteral("Эта раскладка уже применена"));
            return;
        }
        m_dispatched = true;
        const auto request = command(current, mode);
        const QPointer<LayoutController> self(this);
        m_bridge->run(QStringLiteral("command"), request, [self, revision, current, mode](QJsonDocument reply) {
            if (!self)
                return;
            self->query(revision, [self, current, mode, accepted = acknowledged(reply)](Target result) {
                const bool stillSame = isPair(mode) ? samePair(current, result) : sameWindow(current, result);
                const bool confirmed = accepted && stillSame && matches(result, mode);
                const auto feedback = confirmed ? QStringLiteral("Раскладка применена") :
                    QStringLiteral("i3 не подтвердил нужную раскладку");
                self->m_selected.clear();
                self->finish(std::move(result), feedback, confirmed ? mode : QString());
                self->m_bridge->refresh();
            });
        });
    });
}

void LayoutController::cancel()
{
    m_selected.clear();
    m_feedback.clear();
    if (!m_dispatched) {
        ++m_revision;
        m_busy = false;
    }
    emit changed();
}

void LayoutController::finish(Target target, const QString &feedback, const QString &committedMode)
{
    m_target = std::move(target);
    m_feedback = feedback;
    m_dispatched = false;
    m_busy = false;
    emit changed();
    if (!committedMode.isEmpty())
        emit committed(committedMode);
}
