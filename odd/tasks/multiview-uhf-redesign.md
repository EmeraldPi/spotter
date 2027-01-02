# Multiview redesign (modelled on UHF)

Objective: bare video tiles with on-demand controls on iOS and tvOS. Branch `feat/tvos-player-controls`; delivery `ask-on-risk`.
Runners: `swift test --package-path SpotterKit`, `scripts/test.sh` (iOS), `scripts/test-tv.sh` (tvOS).

## Specs
- S1 "we can get rid of the score overlay and boarder in multiview". Dark gray background; 16:9 rounded tiles in every layout.
- S2 Landscape is a 2×2 grid; "if there's three then it's 2 in the first row and on the second row the video is centered".
- S3 iPhone portrait: always the equal stack, four streams allowed, corners stay rounded ("it should stay rounded when it switches back to portrait").
- S4 Tapping a tile shows its channel name, Unmute, Replace, Close (and Pin in Featured), labels all one size. "the current audio the unmute button is greyed out".
- S5 Featured layout: one big stream, the others in a row over its lower part. "when you hit pin and the channel is pinned that channel is automatically unmuted"; Pin is filled and "greyed out" on the featured stream. Unmute only moves sound.
- S6 Bottom bar: Layout, Close (asks before stopping everything). iPhone adds Games and hides the tab bar while streams are open; No Add on any platform: streams are added from a game page. It never covers the video.
- S7 tvOS: the same, plus "an additional layout where the overlayed channels in the featured layout are stacked vertically on the right side of the screen". With two streams the small one overlaps the big one's bottom-right corner; "then it compacts with more streams".
- Layout, pin and unmute never reload an engine. Failed streams keep Retry and Next.

## Tasks
- [x] T1 (S2, S3, S5) shared geometry and pinning, inline (RED then GREEN)
- [ ] T2 (S1-S6) iPhone and iPad, inline: implemented, waiting for the owner's check on real streams
- [ ] T3 (S7) Apple TV, inline: implemented, waiting for the owner's check on real streams

## Log
- L1 2026-12-31 owner: "So I think we can get rid of the score overlay and boarder in multiview. It's rather redundant when the games have the scores displayed. I'd like to model multiview after the UHF app." Later: "Yes, start steps 1 and 2, including four streams in iPhone portrait."
- 2026-12-31 owner sent seven Apple TV photos of UHF: no separate tile highlight; focus moves between tile buttons; row at the trailing edge in Featured; third layout stacks the small tiles at the right.
- 2026-12-31 gates before commit: tvOS 157 passed; iOS unit 863 (2 known issues), iOS UI 6, package suites and rules check passed. Owner approved committing T1-T3 together and a TestFlight upload.
- 2026-12-31 owner on iOS build 202612312138: "it looks pretty good. I think it's just weird because we have a tab bar", then "I think we can eliminate the Add button since the games screen is easier to navigate for finding a stream".
- 2026-12-31 owner, with three photos: "For tvOS I remembered that the side featured layout with two videos is like this" (small tile over the corner) "And then it compacts with more streams" (side by side).
- 2027-01-01 owner: "The multiview on iOS looks great". Then for Apple TV: "Yes remove Add on apple tv too." and "1. In the bottom row overlay, with only two streams, there is no way to navigate to the smaller stream's buttons." "2. If you hit the back button on the remote when you are on a stream's controls or the button settings buttons i would expect the tab bar and the settings to disappear. instead the focus goes back to the multiview tab." "3. If you stay on the multiview tab the timer to disappear the controls does not start and therefore the controls and tab bar never go away"
