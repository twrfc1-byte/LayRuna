// Games catalog for the Study Hub (mirrors GamesHubView tiles: pastel icon
// square + matching border). `live: false` renders as "Coming Soon".
import { BookOpen, Ear, Grid2x2, Hash, MessageSquareText, MessagesSquare, Mic, Puzzle, Zap, type LucideIcon } from "lucide-react";

/** Keys used in `state.gameBest` (and `finishGame(bestKey, score)`). */
export type GameBestKey = "flash_match" | "speed_round" | "listen_pick" | "sentence_builder" | "say_it";

export interface GameDef {
  id: string;
  route: string;
  nameKey: string;
  descKey: string;
  icon: LucideIcon;
  color: string;
  /** i18n key: one line on what the game trains ("How it helps"). */
  skill: string;
  live: boolean;
  /** Where the high score lives in state.gameBest (live games only). */
  bestKey?: GameBestKey;
  /** Fill the icon glyph (iOS uses filled SF Symbols for these). */
  filled?: boolean;
}

export const GAMES: GameDef[] = [
  { id: "flash-match", route: "/games/flash-match", nameKey: "games.flash_match", descKey: "games.memory_matching", icon: Grid2x2, color: "#0a84ff", skill: "web.games.skill.flash_match", live: true, bestKey: "flash_match" },
  { id: "speed-round", route: "/games/speed-round", nameKey: "games.speed_round", descKey: "games.beat_the_clock", icon: Zap, color: "#ff9500", skill: "web.games.skill.speed_round", live: true, bestKey: "speed_round", filled: true },
  { id: "listen-pick", route: "/games/listen-pick", nameKey: "games.listening_game", descKey: "games.audio_challenge", icon: Ear, color: "#bf40bf", skill: "web.games.skill.listening", live: true, bestKey: "listen_pick" },
  { id: "sentence-builder", route: "/games/sentence-builder", nameKey: "web.games.sentence.name", descKey: "web.games.sentence.desc", icon: Puzzle, color: "#ff2d55", skill: "web.games.skill.sentence", live: true, bestKey: "sentence_builder" },
  { id: "say-it", route: "/games/say-it", nameKey: "web.games.say_it.name", descKey: "web.games.say_it.desc", icon: Mic, color: "#5856d6", skill: "web.games.skill.say_it", live: true, bestKey: "say_it" },
  { id: "scenario", route: "/games/scenario", nameKey: "games.scenario", descKey: "games.real_conversations", icon: MessagesSquare, color: "#30b050", skill: "web.games.skill.scenario", live: false },
  { id: "story", route: "/games/story", nameKey: "games.storytelling", descKey: "games.storytelling_subtitle", icon: BookOpen, color: "#af52de", skill: "web.games.skill.story", live: false, filled: true },
  { id: "alphabet", route: "/games/alphabet", nameKey: "games.alphabet", descKey: "games.alphabet_subtitle", icon: MessageSquareText, color: "#00b5c8", skill: "web.games.skill.alphabet", live: false },
  { id: "numbers", route: "/games/numbers", nameKey: "games.numbers", descKey: "games.numbers_subtitle", icon: Hash, color: "#c99700", skill: "web.games.skill.numbers", live: false },
];
