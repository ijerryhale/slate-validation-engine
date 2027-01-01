# Subtitle Sidecar Fixtures

This directory contains the public subtitle and closed-caption corpus. Files
are grouped first by expected classification (`valid` or `invalid`) and then
by format (`itt`, `scc`, `srt`, or `ttml`, including `.dfxp`). Basenames use
lowercase kebab-case and describe the behavior or case exercised.

## Reference movie and timing

The [reference movie](../media_mov/valid/source-chapters-crop.mov)
has a Slate playback duration of 75.176 seconds and embedded 30000/1001 fps non-drop timecode
starting at `00:00:00:00`. Full-duration SRT, iTT, and TTML cases end their
final cue at elapsed clock time `00:01:15.176` (`00:01:15,176` in SRT).
Valid SCC files start their final caption event at `00:01:14:00` and hold it
through the movie out. The packet decoder case uses the drop-frame label
`00:01:14;00`.

[subtitle-nested.dfxp](valid/ttml/subtitle-nested.dfxp) is a short regression
for nested timing offsets. On the reference movie, the first cue spans
3–7 s and includes the inline word `DFXP`. The second cue spans 9–13 s.

Invalid fixtures cover malformed input, cues that begin after the reference
movie ends, and files that contain cues beyond its duration. Their content is
intentionally left outside the valid timeline contract.

`valid/srt/identity-a/` and `identity-b/` intentionally contain the same
basename. They exercise path-based identity for same-named sidecars.

## TTML playback

Turn off **View → Autoload Sidecars** before opening the reference movie,
then load one TTML test sidecar at a time. The TTML guide includes
[writing-mode comparisons](valid/ttml/README.md#writing-mode-playback-checks)
and [color and background checks](valid/ttml/README.md#color-and-background-playback-checks)
for wrapped spans, alpha blending, and region visibility between cues.

The [fixture manifest](../fixtures.json) lists the sidecars and accompanying
layout payloads under `subtitleCorpus`.
