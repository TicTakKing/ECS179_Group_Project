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
