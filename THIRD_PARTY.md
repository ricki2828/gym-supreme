# Third-party material

- Fonts in `assets/fonts`: Barlow Condensed, Plus Jakarta Sans and JetBrains Mono, SIL Open Font License 1.1.
  Licence texts: `assets/fonts/OFL-*.txt`.
- Exercise data (lane C): `yuhonas/free-exercise-db`, https://github.com/yuhonas/free-exercise-db, Unlicense (public domain).
  Only data fields are used (names, muscles, force, mechanic, level), trimmed copy at `tools/data/free-exercise-db.trim.json`.
  No images and no instruction text; exercise cues are our own. Licence text, copied verbatim from its `LICENSE.md`:

  > This is free and unencumbered software released into the public domain.
  >
  > Anyone is free to copy, modify, publish, use, compile, sell, or
  > distribute this software, either in source code form or as a compiled
  > binary, for any purpose, commercial or non-commercial, and by any
  > means.
  >
  > In jurisdictions that recognize copyright laws, the author or authors
  > of this software dedicate any and all copyright interest in the
  > software to the public domain. We make this dedication for the benefit
  > of the public at large and to the detriment of our heirs and
  > successors. We intend this dedication to be an overt act of
  > relinquishment in perpetuity of all present and future rights to this
  > software under copyright law.
  >
  > THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
  > EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
  > MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
  > IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
  > OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
  > ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
  > OTHER DEALINGS IN THE SOFTWARE.
  >
  > For more information, please refer to <https://unlicense.org>
- Sentence box (flag `coach_nl`, opt-in): sends the typed sentence, gym names and the app's block and equipment lists to the
  Gym Supreme coach service (`POST /v1/gym/edit`), which uses an AI model provider to read it. No workout,
  date, weight or body data is sent. Provider and its terms: to be filled in by the server lane
  (placeholder, unverified). Off until the user taps Allow.
