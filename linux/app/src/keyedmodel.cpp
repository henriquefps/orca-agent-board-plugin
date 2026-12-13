#include "keyedmodel.h"

#include <QSet>

const QStringList KeyedListModel::s_nestedFields = {QStringLiteral("children"), QStringLiteral("cards"), QStringLiteral("tasks")};

KeyedListModel::KeyedListModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int KeyedListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_rows.size();
}

QHash<int, QByteArray> KeyedListModel::roleNames() const
{
    return {{KeyRole, "key"}, {KindRole, "kind"}, {ItemRole, "item"}, {KidsRole, "kids"}, {CardsRole, "cards"}, {TasksRole, "tasks"}};
}

QVariant KeyedListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case KeyRole:
        return r.key;
    case KindRole:
        return r.item.value(QStringLiteral("kind"));
    case ItemRole:
        return r.item;
    case KidsRole:
        return QVariant::fromValue<QObject *>(r.nested.value(QStringLiteral("children")));
    case CardsRole:
        return QVariant::fromValue<QObject *>(r.nested.value(QStringLiteral("cards")));
    case TasksRole:
        return QVariant::fromValue<QObject *>(r.nested.value(QStringLiteral("tasks")));
    }
    return {};
}

QString KeyedListModel::keyOf(const QJsonObject &o)
{
    const QString id = o.value(QStringLiteral("id")).toString();
    return id.isEmpty() ? o.value(QStringLiteral("key")).toString() : id;
}

QVariantMap KeyedListModel::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row).item : QVariantMap{};
}

int KeyedListModel::indexOf(const QString &key) const
{
    for (int i = 0; i < m_rows.size(); ++i)
        if (m_rows.at(i).key == key)
            return i;
    return -1;
}

KeyedListModel *KeyedListModel::nested(int row, const QString &field) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row).nested.value(field) : nullptr;
}

KeyedListModel::Row KeyedListModel::makeRow(const QString &key, const QJsonObject &o)
{
    Row r;
    r.key = key;
    for (const QString &f : s_nestedFields)
        if (o.contains(f))
            r.nested.insert(f, new KeyedListModel(this));
    return r;
}

// Sets a row's item and updates its nested models; emits dataChanged for the item only when it changed.
void KeyedListModel::fill(Row &row, const QJsonObject &o, int index)
{
    QJsonObject flat = o;
    for (const QString &f : s_nestedFields) {
        if (!o.contains(f))
            continue;
        flat.remove(f);
        KeyedListModel *m = row.nested.value(f);
        bool created = false;
        if (!m) {
            m = new KeyedListModel(this);
            row.nested.insert(f, m);
            created = true;
        }
        m->update(o.value(f).toArray());
        if (created && index >= 0) {
            const QModelIndex mi = createIndex(index, 0);
            Q_EMIT dataChanged(mi, mi, {KidsRole, CardsRole, TasksRole});
        }
    }
    const QVariantMap item = flat.toVariantMap();
    if (item != row.item) {
        row.item = item;
        if (index >= 0) {
            const QModelIndex mi = createIndex(index, 0);
            Q_EMIT dataChanged(mi, mi, {ItemRole, KindRole});
        }
    }
}

void KeyedListModel::update(const QJsonArray &items)
{
    // Keys of the new list, made unique (a repeated key gets "#n") so each row has one.
    QList<QString> keys;
    QList<QJsonObject> objs;
    QHash<QString, int> seen;
    for (const QJsonValue &v : items) {
        const QJsonObject o = v.toObject();
        QString k = keyOf(o);
        const int n = seen.value(k, 0);
        seen[k] = n + 1;
        if (n > 0)
            k += QLatin1Char('#') + QString::number(n);
        keys.append(k);
        objs.append(o);
    }
    const QSet<QString> wanted(keys.begin(), keys.end());
    const int before = m_rows.size();

    // 1. Remove rows whose key is gone (from the end, so indexes stay valid).
    for (int i = m_rows.size() - 1; i >= 0; --i) {
        if (wanted.contains(m_rows.at(i).key))
            continue;
        beginRemoveRows({}, i, i);
        const Row r = m_rows.takeAt(i);
        endRemoveRows();
        for (KeyedListModel *m : r.nested)
            m->deleteLater();
    }

    // 2. Walk the new order: keep, move or insert each key at its place.
    for (int i = 0; i < keys.size(); ++i) {
        const QString &k = keys.at(i);
        if (i < m_rows.size() && m_rows.at(i).key == k) {
            fill(m_rows[i], objs.at(i), i);
            continue;
        }
        int j = -1;
        for (int x = i + 1; x < m_rows.size(); ++x)
            if (m_rows.at(x).key == k) {
                j = x;
                break;
            }
        if (j >= 0) {
            beginMoveRows({}, j, j, {}, i);
            m_rows.move(j, i);
            endMoveRows();
            fill(m_rows[i], objs.at(i), i);
        } else {
            Row r = makeRow(k, objs.at(i));
            fill(r, objs.at(i), -1);
            beginInsertRows({}, i, i);
            m_rows.insert(i, r);
            endInsertRows();
        }
    }
    if (m_rows.size() != before)
        Q_EMIT countChanged();
}
