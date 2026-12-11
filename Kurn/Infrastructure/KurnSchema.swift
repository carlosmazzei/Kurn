//
//  KurnSchema.swift
//  Kurn
//
//  Single source of truth for the app's SwiftData model graph. Production
//  (`KurnApp`), the screenshot in-memory container, and `TestModelContainer`
//  used to each list the eleven `@Model` types by hand, which made it possible
//  for the three to silently diverge (a model added to one and missed in
//  another compiles fine — SwiftData just never persists it there). This file
//  is the fix: everything downstream now reads `KurnModelGraph`.
//
//  `KurnSchemaV1` is also the first `VersionedSchema` this app has declared —
//  every store shipped before this file existed was opened with a bare,
//  unversioned `Schema([...])`. Declaring the current graph as version 1.0.0
//  does not by itself change what is on disk; it gives future model changes a
//  place to add version 1.1.0/2.0.0 and a `MigrationStage` between them,
//  which is the point of the versioned baseline.
//  `LegacyStoreAdoptionTests` proves an existing store created the old,
//  unversioned way still opens through this schema and migration plan without
//  data loss — see that file for why this is tested with a same-run generated
//  fixture rather than a committed binary store file.
//

import SwiftData

/// Version 1.0.0 of the app's model graph: exactly the eleven `@Model` types
/// that existed before this file did, as they were shaped *then*. The entries
/// below resolve to the frozen nested copies in `KurnSchemaV1Models.swift`
/// (`KurnSchemaV1.Meeting`, …), not to the live classes: a `VersionedSchema`
/// that lists the live classes is redefined by every edit to them, stops
/// matching the stores it is supposed to describe, and leaves the migration
/// plan with no version to migrate *from*. Nothing here may change — a model
/// change goes into the current version's live classes plus a new
/// `KurnSchemaVn` and `MigrationStage`.
enum KurnSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Meeting.self,
            Recording.self,
            Transcript.self,
            Speaker.self,
            Summary.self,
            Folder.self,
            Tag.self,
            SmartFolder.self,
            SemanticChunk.self,
            WikiArticle.self,
            GeneratedDocument.self
        ]
    }
}

/// Version 1.1.0: adds `ChatSession` (saved "chat with your meetings"
/// conversations) and its cascade relationship on `Meeting`. Both are
/// additive — a new entity and a new to-many relationship, nothing renamed or
/// removed — which is exactly what `MigrationStage.lightweight` below exists
/// for: SwiftData infers the migration from the two schemas without a custom
/// transform. Frozen (see `KurnSchemaV2Models.swift`) now that a later version
/// is current.
enum KurnSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 1, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Meeting.self,
            Recording.self,
            Transcript.self,
            Speaker.self,
            Summary.self,
            Folder.self,
            Tag.self,
            SmartFolder.self,
            SemanticChunk.self,
            WikiArticle.self,
            GeneratedDocument.self,
            ChatSession.self
        ]
    }
}

/// Version 1.2.0: adds `MeetingPhoto` (a timestamped, in-meeting photo
/// captured during recording) and its cascade relationship on `Recording`.
/// Purely additive, same shape as V2's own addition of `ChatSession`, so a
/// lightweight stage covers it. Frozen (see `KurnSchemaV3Models.swift`) now
/// that `KurnSchemaV4` is current.
enum KurnSchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 2, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Meeting.self,
            Recording.self,
            Transcript.self,
            Speaker.self,
            Summary.self,
            Folder.self,
            Tag.self,
            SmartFolder.self,
            SemanticChunk.self,
            WikiArticle.self,
            GeneratedDocument.self,
            ChatSession.self,
            MeetingPhoto.self
        ]
    }
}

/// Version 1.3.0: adds `MeetingAttachment` (a document — a PDF — attached to
/// a meeting as reference material for its summaries) and its cascade
/// relationship on `Meeting`. Purely additive again, so a lightweight stage
/// covers it. Frozen in `KurnSchemaV4Models.swift` and `KurnSchemaV4LibraryModels.swift`.
enum KurnSchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 3, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Meeting.self,
            Recording.self,
            Transcript.self,
            Speaker.self,
            Summary.self,
            Folder.self,
            Tag.self,
            SmartFolder.self,
            SemanticChunk.self,
            WikiArticle.self,
            GeneratedDocument.self,
            ChatSession.self,
            MeetingPhoto.self,
            MeetingAttachment.self
        ]
    }
}

/// Frozen 1.4.0 graph. Never replace its types with live classes.
enum KurnSchemaV5: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 4, 0) }
    static var models: [any PersistentModel.Type] {
        [Meeting.self, Recording.self, Transcript.self, Speaker.self, Summary.self, Folder.self,
         Tag.self, SmartFolder.self, SemanticChunk.self, WikiArticle.self, GeneratedDocument.self,
         ChatSession.self, MeetingPhoto.self, MeetingAttachment.self]
    }
}

/// Frozen 1.5.0 graph: V5 plus the canonical harness session storage (content
/// conversion is resumable per session, after open). Frozen in
/// `KurnSchemaV6Models.swift`, `KurnSchemaV6LibraryModels.swift` and
/// `KurnSchemaV6HarnessModels.swift`; never replace its types with live classes.
enum KurnSchemaV6: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 5, 0) }
    static var models: [any PersistentModel.Type] {
        [Meeting.self, Recording.self, Transcript.self, Speaker.self, Summary.self, Folder.self,
         Tag.self, SmartFolder.self, SemanticChunk.self, WikiArticle.self, GeneratedDocument.self,
         ChatSession.self, MeetingPhoto.self, MeetingAttachment.self,
         HarnessSessionEntry.self, HarnessArtifactRevision.self, HarnessSessionRecord.self]
    }
}

/// Frozen 1.6.0 graph: V6 plus the Knowledge Engine's canonical layer and what runs
/// it (CLAUDE.md, "Knowledge Engine decisions"). Purely additive — ten new
/// entities related by persisted UUIDs, no relationship on any existing
/// entity — so a lightweight stage covered it. A meeting without a
/// `SourceContextLink` is in context `unknown`, so upgrading wrote nothing.
/// Frozen in `KurnSchemaV7Models.swift`, `KurnSchemaV7LibraryModels.swift`,
/// `KurnSchemaV7HarnessModels.swift` and `KurnSchemaV7KnowledgeModels.swift`;
/// never replace its types with live classes.
enum KurnSchemaV7: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 6, 0) }
    static var models: [any PersistentModel.Type] {
        [Meeting.self, Recording.self, Transcript.self, Speaker.self, Summary.self, Folder.self,
         Tag.self, SmartFolder.self, SemanticChunk.self, WikiArticle.self, GeneratedDocument.self,
         ChatSession.self, MeetingPhoto.self, MeetingAttachment.self,
         HarnessSessionEntry.self, HarnessArtifactRevision.self, HarnessSessionRecord.self,
         KnowledgeEntity.self, KnowledgeAssertion.self, KnowledgeEvidence.self,
         KnowledgeEvent.self, KnowledgeRelation.self, KnowledgeJob.self,
         KnowledgeRevision.self, KnowledgeReview.self, KnowledgeContext.self,
         SourceContextLink.self]
    }
}

/// Version 1.7.0: adds the per-entity page projection rows (K8.3): one rebuildable
/// `KnowledgePageProjection` per entity page, keyed by its claim digest. Purely additive
/// (a new entity related to nothing by relationship), so a lightweight stage covers it,
/// and nothing is written on upgrade: no row means "project from the canonical store".
enum KurnSchemaV8: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 7, 0) }
    static var models: [any PersistentModel.Type] {
        [Kurn.Meeting.self, Kurn.Recording.self, Kurn.Transcript.self, Kurn.Speaker.self,
         Kurn.Summary.self, Kurn.Folder.self, Kurn.Tag.self, Kurn.SmartFolder.self,
         Kurn.SemanticChunk.self, Kurn.WikiArticle.self, Kurn.GeneratedDocument.self,
         Kurn.ChatSession.self, Kurn.MeetingPhoto.self, Kurn.MeetingAttachment.self,
         Kurn.HarnessSessionEntry.self, Kurn.HarnessArtifactRevision.self, Kurn.HarnessSessionRecord.self,
         Kurn.KnowledgeEntity.self, Kurn.KnowledgeAssertion.self, Kurn.KnowledgeEvidence.self,
         Kurn.KnowledgeEvent.self, Kurn.KnowledgeRelation.self, Kurn.KnowledgeJob.self,
         Kurn.KnowledgeRevision.self, Kurn.KnowledgeReview.self, Kurn.KnowledgeContext.self,
         Kurn.SourceContextLink.self, Kurn.KnowledgePageProjection.self]
    }
}

/// All changes through V8 are additive and use lightweight migration.
enum KurnSchemaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [KurnSchemaV1.self, KurnSchemaV2.self, KurnSchemaV3.self, KurnSchemaV4.self, KurnSchemaV5.self,
         KurnSchemaV6.self, KurnSchemaV7.self, KurnSchemaV8.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: KurnSchemaV1.self, toVersion: KurnSchemaV2.self),
            .lightweight(fromVersion: KurnSchemaV2.self, toVersion: KurnSchemaV3.self),
            .lightweight(fromVersion: KurnSchemaV3.self, toVersion: KurnSchemaV4.self),
            .lightweight(fromVersion: KurnSchemaV4.self, toVersion: KurnSchemaV5.self),
            .lightweight(fromVersion: KurnSchemaV5.self, toVersion: KurnSchemaV6.self),
            .lightweight(fromVersion: KurnSchemaV6.self, toVersion: KurnSchemaV7.self),
            .lightweight(fromVersion: KurnSchemaV7.self, toVersion: KurnSchemaV8.self)
        ]
    }
}

/// What `KurnApp`, `ModelContainerBootstrap`, the screenshot container, and
/// `TestModelContainer` should all build their `ModelContainer` from, instead
/// of each re-listing the model types.
enum KurnModelGraph {
    /// The current model graph, for call sites that need the bare type list
    /// (e.g. an in-memory test container with no migration concerns).
    static var currentModels: [any PersistentModel.Type] {
        KurnSchemaV8.models
    }

    /// The versioned schema production and screenshot containers should use.
    static var schema: Schema {
        Schema(versionedSchema: KurnSchemaV8.self)
    }

    /// The version a store written by the current graph is at — what backup
    /// metadata and diagnostics should record, so it moves with `schema`
    /// rather than being pinned to whichever version happened to be current
    /// when the call site was written.
    static var currentSchemaVersion: Schema.Version {
        KurnSchemaV8.versionIdentifier
    }

    /// The migration plan production and screenshot containers should use.
    static var migrationPlan: any SchemaMigrationPlan.Type {
        KurnSchemaMigrationPlan.self
    }
}
