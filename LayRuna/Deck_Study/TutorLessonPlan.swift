// TutorLessonPlan.swift
// LayRuna — Structured classroom-style tutor lesson (teaching beats + timed MCQs).

import Foundation

/// One step in a layer-aligned lesson (instruction audio block or multiple-choice question).
struct TutorLessonSegment: Codable, Identifiable, Equatable {
    let id: String
    /// `"instruction"` or `"mcq"`
    let kind: String
    
    /// Spoken/read content for `instruction` (learner's base language, weave in target phrases).
    let instructionText: String?
    
    /// Multiple-choice fields (required when kind == mcq)
    let prompt: String?
    let options: [String]?
    let correctIndex: Int?
    let explanation: String?
    /// Seconds the learner has to think before we nudge (timer is soft — they can still answer after).
    let thinkSeconds: Int?
    
    enum CodingKeys: String, CodingKey {
        case id, kind, instructionText, prompt, options, choices, correctIndex, explanation, thinkSeconds
    }
    
    init(
        id: String,
        kind: String,
        instructionText: String?,
        prompt: String?,
        options: [String]?,
        correctIndex: Int?,
        explanation: String?,
        thinkSeconds: Int?
    ) {
        self.id = id
        self.kind = kind
        self.instructionText = instructionText
        self.prompt = prompt
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.thinkSeconds = thinkSeconds
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        instructionText = try c.decodeIfPresent(String.self, forKey: .instructionText)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        let fromOptions = try c.decodeIfPresent([String].self, forKey: .options)
        let fromChoices = try c.decodeIfPresent([String].self, forKey: .choices)
        let merged = fromOptions ?? fromChoices
        options = merged.map { Self.trimOptionStrings($0) }
        correctIndex = try c.decodeIfPresent(Int.self, forKey: .correctIndex)
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation)
        thinkSeconds = try c.decodeIfPresent(Int.self, forKey: .thinkSeconds)
    }
    
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(instructionText, forKey: .instructionText)
        try c.encodeIfPresent(prompt, forKey: .prompt)
        try c.encodeIfPresent(options, forKey: .options)
        try c.encodeIfPresent(correctIndex, forKey: .correctIndex)
        try c.encodeIfPresent(explanation, forKey: .explanation)
        try c.encodeIfPresent(thinkSeconds, forKey: .thinkSeconds)
    }
    
    private static func trimOptionStrings(_ raw: [String]) -> [String] {
        raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    
    var isInstruction: Bool {
        let k = kind.lowercased()
        return k == "instruction" || k == "teach" || k == "teaching"
    }
    var isMCQ: Bool {
        let k = kind.lowercased()
        return k == "mcq" || k == "multiple_choice" || k == "question"
    }
}

struct TutorLessonPlan: Codable, Equatable {
    let title: String
    let segments: [TutorLessonSegment]
    
    /// Validated segments only (skip malformed entries).
    func validatedSegments() -> [TutorLessonSegment] {
        segments.filter { seg in
            if seg.isInstruction {
                guard let t = seg.instructionText?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return false }
                return true
            }
            if seg.isMCQ {
                guard let raw = seg.options, raw.count >= 2,
                      let ci = seg.correctIndex, ci >= 0, ci < raw.count else { return false }
                let opts = raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let p = seg.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty,
                      opts.allSatisfy({ !$0.isEmpty }) else { return false }
                return true
            }
            return false
        }
    }
}
