# Knowable lesson widgets

A Knowable lesson is mostly text: plain words first, then the full theory with its derivations, then a problem. Write **3–6 sections** (`<section><h2>…</h2>`), one core idea each. Widgets are an optional extra. Use **0–2 in the whole lesson**, at most one per section, and only where interacting explains something better than text can. A lesson with no widgets is fine. Never use a widget in place of an explanation, a derivation or a worked step.

Widgets are declarative markup. They must:

- be a `<div data-widget="TYPE">` inside a lesson section;
- use only the data attributes shown below, plus `type="button"`, `role`, `tabindex` and `aria-*`;
- read as a normal explanation when JavaScript and CSS are unavailable (no empty placeholders, no hidden essential content);
- keep every explanation, formula, worked step and answer visible outside the widget, so the lesson still teaches without interaction;
- write every label, question, option, note and feedback label in the course language;
- avoid `<script>`, `<style>`, classes, inline styles, forms, images and SVG. The reader adds its own classes and drawing.

Every widget starts with a visible label and (for scored widgets) a score. The reader updates the score. Always put `data-correct-label` and `data-incorrect-label` on scored widgets, written in the course language ("Correct", "Not quite" / "Correcto", "Casi").

## key — one sentence, hidden words reveal on tap

```html
<div data-widget="key">
  <p data-widget-label>🔑 Key idea</p>
  <p data-key>A test can see what a system <button type="button" data-mask>does</button>, not what it <button type="button" data-mask>experiences</button>.</p>
  <p data-after>Matching a human's output is evidence of <strong>performance</strong>, not proof of <strong>understanding</strong>.</p>
</div>
```

Use 1–3 masks. Keep the sentence short enough to stay on three lines.

## judge — claim cards; the student drags or votes

```html
<div data-widget="judge" data-correct-label="Correct" data-incorrect-label="Not quite">
  <div data-head><p data-widget-label>⚖️ You're the judge</p><span data-score>0/3</span></div>
  <p data-question>Can a behavior test show this?</p>
  <div data-deck>
    <div data-card data-answer="yes" data-why="That is observable output."><p>The AI wrote a relevant reply</p></div>
    <div data-card data-answer="no" data-why="Feelings are not in the transcript."><p>The AI genuinely feels worried</p></div>
    <div data-card data-answer="yes" data-why="Still behavior, just more of it."><p>The AI explained its reply</p></div>
  </div>
  <div data-actions><button type="button" data-vote="no">✕ Can't show</button><button type="button" data-vote="yes">✓ Can show</button></div>
  <p data-feedback></p>
</div>
```

Use 3–4 cards, each with `data-answer="yes"` or `data-answer="no"` and a one-line `data-why`. The first card is on top.

## sort — move chips into buckets

```html
<div data-widget="sort" data-correct-label="Correct" data-incorrect-label="Not quite">
  <div data-head><p data-widget-label>🧺 Sort it</p><span data-score>0/4</span></div>
  <div data-pool>
    <button type="button" data-item="a">Gives a human-like answer</button>
    <button type="button" data-item="b">Has genuine empathy</button>
    <button type="button" data-item="a">Explains its reply</button>
    <button type="button" data-item="b">Has a moral sense</button>
  </div>
  <div data-buckets>
    <div data-bucket="a" role="button" tabindex="0"><strong>🔍 A test can show</strong><div data-bucket-items></div></div>
    <div data-bucket="b" role="button" tabindex="0"><strong>🫥 A test can't show</strong><div data-bucket-items></div></div>
  </div>
  <p data-feedback></p>
</div>
```

Every `data-item` value must match a `data-bucket` value. Use 4–6 chips and two or three buckets.

## steps — a worked example the student plays and probes

```html
<div data-widget="steps" data-correct-label="Good" data-incorrect-label="Look again">
  <div data-head><p data-widget-label>🧪 Worked example</p><span data-score>0/3</span></div>
  <div data-chat>
    <p data-message data-from="me">I'm worried about failing my exam.</p>
    <p data-message data-from="ai" data-typing>…</p>
    <p data-message data-from="ai" data-reply>That sounds stressful. <button type="button" data-hot="0">What the test sees</button> <button type="button" data-hot="1">What it cannot conclude</button></p>
  </div>
  <div data-notes>
    <div data-note="0"><strong>👀 Observed</strong>A relevant, supportive reply.</div>
    <div data-note="1"><strong>📏 Limit the claim</strong>It performed well in this conversation, nothing more.</div>
    <div data-note="2"><strong>🚫 Don't infer</strong>That the system feels concern for you.</div>
  </div>
  <button type="button" data-play>▶ Play the conversation</button>
  <button type="button" data-last>And what can't we say? →</button>
</div>
```

Use two `data-hot` buttons and two or three `data-note` blocks. The last note is revealed by `data-last`.

## predict — commit to an answer, with confidence

```html
<div data-widget="predict" data-correct-label="Exactly" data-incorrect-label="Close, but no">
  <p data-widget-label>🔮 Predict, then reveal</p>
  <p data-question>A harder test asks the system to explain itself. What has it established?</p>
  <div data-confidence><span>How sure are you?</span><div data-confidence-slider role="slider" tabindex="0" aria-label="Confidence" aria-valuemin="0" aria-valuemax="100" aria-valuenow="50"><span data-confidence-fill></span></div><strong data-confidence-label>50%</strong></div>
  <div data-options>
    <button type="button" data-option data-correct="false" data-pct="31"><span>It understands empathy</span></button>
    <button type="button" data-option data-correct="true" data-pct="58"><span>A broader set of observable skills</span></button>
    <button type="button" data-option data-correct="false" data-pct="11"><span>Nothing at all</span></button>
  </div>
  <div data-reveal><strong data-verdict></strong>Harder tests strengthen evidence of task capability. They still don't turn behavior into proof of inner experience. <small>Bars show how other students answered.</small></div>
</div>
```

Exactly one `data-correct="true"`. `data-pct` on predicted options shows the class poll after answering.

## meter — change one input, watch what moves

```html
<div data-widget="meter" data-correct-label="Good" data-incorrect-label="Look again">
  <p data-widget-label>🎚️ Make the test harder</p>
  <div data-gauges>
    <figure data-gauge="capability"><div data-dial><span data-needle></span></div><figcaption>Evidence it can <b>do the tasks</b></figcaption></figure>
    <figure data-gauge="understanding"><div data-dial><span data-needle></span></div><figcaption>Evidence it <b>understands like a human</b></figcaption></figure>
  </div>
  <div data-tasks>
    <button type="button" data-task="1">💬 Supportive reply</button>
    <button type="button" data-task="2">🧠 Explain why</button>
    <button type="button" data-task="3">⏱️ 20-min chat</button>
    <button type="button" data-task="4">👥 Five judges</button>
  </div>
  <p data-meter-note>Add tasks. Watch which needle moves.</p>
</div>
```

Use both gauges named exactly `capability` and `understanding`, and 3–4 `data-task` buttons numbered from 1.

## match — pair terms with meanings

```html
<div data-widget="match" data-correct-label="Paired" data-incorrect-label="Try another pair">
  <div data-head><p data-widget-label>🔗 Match the pairs</p><span data-score>0/3</span></div>
  <div data-match>
    <div data-lefts><button type="button" data-left="1">Turing test</button><button type="button" data-left="2">Generated empathy</button><button type="button" data-left="3">Harder test</button></div>
    <div data-rights><button type="button" data-right="3">More evidence of capability</button><button type="button" data-right="1">Checks behavior against a human's</button><button type="button" data-right="2">Caring words with no feeling proven</button></div>
  </div>
  <p data-feedback></p>
</div>
```

Each `data-left` value needs exactly one `data-right` with the same value. Use 3–4 pairs.

## check — one quick question with feedback

```html
<div data-widget="check" data-correct-label="Correct" data-incorrect-label="Not quite">
  <div data-head><p data-widget-label>✅ Quick check</p><span data-streak hidden>🔥 1</span></div>
  <p data-question>An AI passes a text-based Turing test. Which conclusion is justified?</p>
  <div data-options>
    <button type="button" data-option data-correct="true"><span>Its outputs were hard to tell apart from a person's in that test</span></button>
    <button type="button" data-option data-correct="false"><span>It thinks the way a person does</span></button>
    <button type="button" data-option data-correct="false"><span>It has emotions</span></button>
  </div>
  <div data-reveal><strong data-verdict></strong>The test is about external behavior in that interaction, nothing more.</div>
</div>
```

Exactly one correct option. Use it only when a quick check adds something the exercises don't already cover.
