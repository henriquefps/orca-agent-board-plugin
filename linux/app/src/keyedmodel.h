#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QVariantMap>

// A list of the engine's items (cards, workspaces, groups, bots, Runs, tasks) keyed by their stable `id` or `key`.
// `update` takes the new list and changes the model in place: rows that stay keep their delegate and only get a
// dataChanged; new keys are inserted, gone keys removed, moved keys moved. Never a reset, so QML keeps scroll
// position, hover and menus across the engine's states.
//
// A row's nested lists (`children`, `cards`, `tasks`) are models of their own, updated the same way, exposed as the
// roles `kids`, `cards` and `tasks`. Everything else is the `item` role (a QVariantMap).
class KeyedListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles { KeyRole = Qt::UserRole + 1, KindRole, ItemRole, KidsRole, CardsRole, TasksRole };

    explicit KeyedListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return m_rows.size(); }
    void update(const QJsonArray &items);

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE int indexOf(const QString &key) const;
    QString keyAt(int row) const { return m_rows.value(row).key; }
    KeyedListModel *nested(int row, const QString &field) const;

    /// The key the engine gives an item: `id`, else `key`.
    static QString keyOf(const QJsonObject &o);

Q_SIGNALS:
    void countChanged();

private:
    struct Row {
        QString key;
        QVariantMap item;
        QHash<QString, KeyedListModel *> nested;
    };
    static const QStringList s_nestedFields;
    Row makeRow(const QString &key, const QJsonObject &o);
    void fill(Row &row, const QJsonObject &o, int index);
    QList<Row> m_rows;
};
