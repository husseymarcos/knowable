# File fixtures

The coursework documents are synthetic and were generated for these tests. They
contain no third-party material.

| Fixture | Coverage |
| --- | --- |
| [long_lecture.pdf](long_lecture.pdf) | 39-page PDF extraction and citation redirects |
| [short_lecture.pdf](short_lecture.pdf) | 15-page PDF processing, page numbers, and preview selection |
| [lecture_deck.pptx](lecture_deck.pptx) | 20 slides, numeric ordering beyond slide 9, blank slides, and embedded JPEG preview |
| [deck_with_blank_slides.pptx](deck_with_blank_slides.pptx) | Uploads and 11-slide extraction, including blank slides 3, 10, and 11 |

[slide_cover.jpeg](slide_cover.jpeg) is the archive member docProps/thumbnail.jpeg
from lecture_deck.pptx, used to verify the cached preview bytes.

[notes.txt](notes.txt) is the existing shared text sample.
[long_notes.txt](long_notes.txt) contains 180 repetitions of `course material `
to cross the chunk boundary. [empty.txt](empty.txt) has zero bytes.
[broken.pptx](broken.pptx) deliberately contains plain text rather than a ZIP
archive, for malformed-file handling.
