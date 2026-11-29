# OpenFoodJournal hosted validation benchmark

On November 29, 2026, two parallel Xcode Cloud checks completed the full OpenFoodJournal validation gate in **5m04s and 4m48s** on matched one-file Swift edits. Both Apple workflow statuses were visible on GitHub by **6m06s and 5m05s**. Pilot that validation design with GitHub as the single Preview uploader. The existing shipping workflows and protections still own releases.

| Full validation gate | Cold | Edit 1 | Edit 2 | Edit 3 |
|---|---|---|---|---|
| GitHub serial | 14:03 | 16:00 | 18:19 | — |
| Xcode Cloud serial | 7:14 | 7:00 | 6:49 | — |
| GitHub split | — | 8:02 | 17:13 | 24:40 |
| Apple unit + GitHub device | — | 5:54 | 17:13 | 8:18 |
| Xcode Cloud split | — | — | 5:04 | 4:48 |


Times run from the earliest provider acceptance to the final successful constituent job. Each warm column uses one SHA for every lane. A dash marks an unmeasured pairing. Apple split runs the unsigned generic-device Debug build-for-testing, Preview build and contract checks concurrently with its native simulator unit action. GitHub split runs the same lanes on separate macOS runners. The hybrid runs Apple's simulator suite and GitHub's device/contract lane. Hosted jobs ran for real. Joining their statuses and dispatching a production release from them was outside the experiment.

- All simulator jobs passed 389 logical tests, skipped the same ten opt-in live contracts and had zero failures. Both providers used Xcode 27.2 (27B52) and the iPhone 18 Pro Max simulator on iOS 27.2 (24B8117). GitHub and Apple used different host macOS versions. All device compiles used the unsigned candidate wrapper from a6f2985.
- On edit 2 GitHub's device job spent 8m30s in queue and 8m43s running. Its queue affected both the GitHub split and hybrid gates. Assuming simultaneous starts and retaining the measured lane durations yields 4m41s Apple split, 8m43s hybrid and 8m47s GitHub split. This is a sensitivity calculation. Warm GitHub cache restores and compiler hit messages were verified separately. Apple allowed managed reuse and exposed no compiler hit count beyond zero logged messages.
- The project ran 22 successful hosted measurements plus one failed Apple setup dispatch. Only two warm edits exercised the Apple split, and the design comparisons share measured lanes. All edits changed one History screen string. The experiment establishes a pilot result for this workload and time window.
- A prior release on e42246d took 14m24s end to end including a 2m56s signed archive and a 2m06s upload/distribution step. The benchmark exercised build/test only and produced zero linked App Store Connect builds. A matched Apple archive, production gate handoff and tester delivery time remain unmeasured. [Base Preview release](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46295097438)
- The Xcode Cloud app (117084) published distinct unit and device action checks on the tested commits. Validate the exact merge/release SHA and expected check source before enabling a single uploader. The experiment changed no branch protections. [Issue 114](https://github.com/kvn8888/OpenFoodJournal/issues/114)

Edit 2 evidence covers commit 9a14d7d. [Apple device](https://appstoreconnect.apple.com/apps/6761086648/ci/builds/0603d69c-dd3b-4889-8566-9898679acbbf) · [Apple full](https://appstoreconnect.apple.com/apps/6761086648/ci/builds/cf68fae2-aa46-4e4e-a68c-585ccb9158db) · [Apple unit](https://appstoreconnect.apple.com/apps/6761086648/ci/builds/8f5fddaf-1394-4987-81b6-222ab873cb00) · [GitHub device](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46301102965) · [GitHub full](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46301102915) · [GitHub unit](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46301102850)

Edit 3 evidence covers commit 2a9ca8c. [Apple device](https://appstoreconnect.apple.com/apps/6761086648/ci/builds/9df912e9-8ad6-49e1-a28d-6d667e2bb3ff) · [Apple unit](https://appstoreconnect.apple.com/apps/6761086648/ci/builds/4756820d-4823-41c6-9b52-bfce48fd0867) · [GitHub device](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46302718826) · [GitHub unit](https://github.com/kvn8888/OpenFoodJournal/actions/runs/46302718731)
