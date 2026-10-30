# Storytelling Game – Custom Illustrations

Stories are more immersive and memorable with images. You can add custom illustrations or photos for each scene.

## How it works

- Each story segment has an **image key** (e.g. `beach_friends_meet`, `cafe_order`).
- The app loads **`story_<imageKey>`** from **Assets.xcassets** (e.g. `story_beach_friends_meet`).
- If the asset exists, it’s shown; otherwise an SF Symbol is used.

## Adding an image

1. In Xcode, open **Assets.xcassets**.
2. Add a new **Image Set** (or use an existing story imageset).
3. Name it exactly: **`story_<imageKey>`**  
   Examples:
   - `story_beach_friends_meet` – e.g. 3 people meeting at the beach
   - `story_beach_friends_talk` – friends talking
   - `story_cafe_order` – someone ordering at a café
   - `story_market_buy` – buying at a market
   - `story_history_cultures_meet` – cultures/history theme
   - `story_fantasy_castle` – fantasy scene
   - `story_city_friends` – friends in the city
4. Drag in your image(s) for 1x, 2x, 3x (or one image and let Xcode scale).

## Suggested keys (match story scenes)

| Key | Scene idea |
|-----|------------|
| `beach_friends_meet` | Diego (or learner) meeting friends at the beach |
| `beach_friends_talk` | Group talking at the beach |
| `beach_food_drink` | Food/drinks at the beach |
| `beach_sunset` | End of day at the beach |
| `cafe_morning` | Morning at a café |
| `cafe_order` | Ordering at the counter |
| `market_buy` | Buying at a market |
| `home_evening` | Evening at home |
| `history_cultures_meet` | Base + target language / history connection |
| `history_words_travel` | Words/language traveling |
| `fantasy_castle` | Castle / fantasy setting |
| `fantasy_magic` | Magic moment |
| `city_friends` | Friends in the city |
| `city_spot` | City location |

After adding an image set, the storytelling game will use it automatically for segments with that key. No code change needed.
