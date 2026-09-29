// Static content ported from the iOS app. All user-facing text is a localization key.

/** `name` = avatar name (LayRunaTutorAvatarLibrary); `nameKey` = personality title. */
export interface Tutor { id: string; name: string; avatar: string; emoji: string; nameKey: string; descKey: string }

// TutorPersonalityLibrary + LayRunaSceneKitAvatar: five personas, each with a 3D avatar and voice.
export const TUTORS: Tutor[] = [
  { id: "friendly", name: "Sofia", avatar: "sofia", emoji: "😊", nameKey: "tutor.friendly.name", descKey: "tutor.friendly.description" },
  { id: "direct", name: "George", avatar: "george", emoji: "🎯", nameKey: "tutor.direct.name", descKey: "tutor.direct.description" },
  { id: "playful", name: "Kayla", avatar: "kayla", emoji: "🎉", nameKey: "tutor.playful.name", descKey: "tutor.playful.description" },
  { id: "calm", name: "Claudia", avatar: "claudia", emoji: "🌿", nameKey: "tutor.calm.name", descKey: "tutor.calm.description" },
  { id: "business", name: "Fred", avatar: "fred", emoji: "💼", nameKey: "tutor.business.name", descKey: "tutor.business.description" },
];
export const tutorById = (id: string) => TUTORS.find((t) => t.id === id) ?? TUTORS[0];

export type Pace = "explorer" | "committed" | "focused";
export const PACES: Record<Pace, { words: number; lessons: number; games: number; cafe: number }> = {
  explorer: { words: 5, lessons: 1, games: 1, cafe: 1 },
  committed: { words: 10, lessons: 1, games: 1, cafe: 1 },
  focused: { words: 20, lessons: 1, games: 2, cafe: 1 },
};

/** Label key for placement levels L0..L5. */
export const PLACEMENT_LABEL_KEYS = [
  "placement.absolute_beginner",
  "placement.level.a1.name",
  "placement.level.a2.name",
  "placement.level.b1.name",
  "placement.level.b2.name",
  "placement.level.c1.name",
];
