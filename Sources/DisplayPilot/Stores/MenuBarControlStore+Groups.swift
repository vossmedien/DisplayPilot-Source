import Foundation

extension MenuBarControlStore {
    func addGroup(named name: String) {
        mutate { configuration in
            let nextOrder = (configuration.groups.map(\.sortOrder).max() ?? -1) + 1
            configuration.groups.append(MenuBarItemGroup(name: name, sortOrder: nextOrder))
        }
    }

    func renameGroup(id: String, name: String) {
        mutate { configuration in
            guard let index = configuration.groups.firstIndex(where: { $0.id == id }) else { return }
            configuration.groups[index].name = name
        }
    }

    func setGroupIcon(id: String, systemImage: String) {
        mutate { configuration in
            guard let index = configuration.groups.firstIndex(where: { $0.id == id }) else { return }
            configuration.groups[index].systemImage = systemImage
        }
    }

    func removeGroup(id: String) {
        mutate { configuration in
            configuration.groups.removeAll { $0.id == id }
            for index in configuration.itemRules.indices where configuration.itemRules[index].groupID == id {
                configuration.itemRules[index].placement = .shelf
                configuration.itemRules[index].groupID = nil
            }
        }
    }

    func moveItem(_ movingItemID: String, before targetItemID: String) {
        guard movingItemID != targetItemID else { return }
        mutate { configuration in
            var rules = configuration.itemRules.sorted { $0.sortOrder < $1.sortOrder }
            guard let sourceIndex = rules.firstIndex(where: { $0.itemID == movingItemID }),
                  let initialTargetIndex = rules.firstIndex(where: { $0.itemID == targetItemID })
            else { return }
            let movingRule = rules.remove(at: sourceIndex)
            let targetIndex = sourceIndex < initialTargetIndex ? initialTargetIndex - 1 : initialTargetIndex
            rules.insert(movingRule, at: targetIndex)
            for index in rules.indices { rules[index].sortOrder = index }
            configuration.itemRules = rules
        }
    }
}
