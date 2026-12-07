# Dialogue files

One file per NPC: `dialogue/<id>.json`, where `<id>` matches their character file
(`entities/characters/<id>.tres`). `DialogueRunner.request_talk(&"<id>")` plays it.
NPCs without a file use `default.json`.

A file is a set of sections. It starts at `"start"`.

```json
{
  "start": [
    {"say": "A line with no choices. Shows Continue."},
    {"ask": "A line with choices", "choices": [
      {"label": "Yes", "do": "recruit"},
      {"label": "Tell me more", "goto": "more"},
      {"label": "No", "do": "fight"}
    ]}
  ],
  "more": [
    {"say": "Another line.", "speaker": "Hero"},
    {"goto": "start"}
  ]
}
```

- `ask` takes at most **2 choices** (that's what fits in the dialogue box).
- `say` / `ask`: the speaker is the NPC unless you add `"speaker": "<name>"`.
- `do`: `recruit` (joins the party), `fight` (starts a fight with them), `leave` (ends the talk).
- `goto`: jump to another section.
- A choice or step can have both `do` and `goto`.
- When the section runs out, the talk ends and you're back to exploring.

## Editing in the editor

Enable **Project Settings > Plugins > Dialogue Editor**, then open the **Dialogue** tab at the top.
Pick a character, add Say / Ask / Choice / Do rows, and drag a Choice or Do port onto another section
to jump there (drag onto empty space to make a new section). **Check** lists problems; **Save** (or Ctrl+S)
writes this same JSON format. The editor adds an `"_editor"` key with node positions; the game ignores it.