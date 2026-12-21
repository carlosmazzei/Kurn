//
//  ChatMessage+TextTurn.swift
//  Kurn
//
//  A `ChatMessage` as the vendor request builders in KurnProviders take it
//  (`TextTurn`), so those builders name no app type.
//

import KurnProviders

extension ChatMessage {
    var textTurn: TextTurn {
        switch role {
        case .system: TextTurn(role: .system, content: content)
        case .user: TextTurn(role: .user, content: content)
        case .assistant: TextTurn(role: .assistant, content: content)
        }
    }
}
