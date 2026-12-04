//
//  EvolutionEntity.swift
//  OnlyWidgetExtension
//
//  Created by Jacklandrin on 2024/6/9.
//

import AppIntents
import OnlySwitchPersistence

struct EvolutionEntity: AppEntity {
    var id: UUID
    var evolution: EvolutionWidgetModel
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Evolution"
    static let defaultQuery = EvolutionQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(evolution.title)")
    }

    @MainActor static func allEvolutions() async -> [EvolutionEntity]  {
        do {
           return try EvolutionCommandEntity.fetchResult()
                .compactMap(EvolutionWidgetModel.init(entity:))
                .map { .init(id: $0.id, evolution: $0) }
        } catch {
            return []
        }
    }
}

struct EvolutionQuery: EntityStringQuery {
    func entities(matching string: String) async throws -> [EvolutionEntity] {
        await EvolutionEntity.allEvolutions()
            .filter{
                $0.evolution.title.range(of: string, options: .caseInsensitive) != nil
            }
    }

    @MainActor
    func entities(for identifiers: [EvolutionEntity.ID]) async throws -> [EvolutionEntity] {
        identifiers.compactMap {
            try? EvolutionCommandEntity.fetchRequest(by: $0)
        }
        .compactMap(EvolutionWidgetModel.init(entity:))
        .map { .init(id: $0.id, evolution: $0) }
    }

    func suggestedEntities() async throws -> [EvolutionEntity] {
        await EvolutionEntity.allEvolutions()
    }

    func defaultResult() async -> EvolutionEntity? {
        await EvolutionEntity.allEvolutions().first
    }

    func defaultResult() -> EvolutionEntity? {
        let id = UUID()
        return EvolutionEntity(id: id, evolution: .init(id: id, title: "Default Evolution", imageName: nil))
    }
}
