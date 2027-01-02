Gate round of this slice, 2027-01-02. The code is written. Review round 1 said FIXES; all seven items were done at tip 9910dd886 (report.md), and NO reviewer has read that tip yet.

1. Nothing of the code is open. The suite and corpus rows were not run because one test of main was red, LandHoldTest.testTheWaitIsARowOfItsOwnAheadOfTheSteps. Main cured it in 69831dbee, and a second test red on Linux, CheckStepMutantsTest.testARunAfterATestChangeTakesOnlyTheOpenMutants, in c0b494aa0: take main in.
2. Run the gate, then the normal end of a fix round. The review that follows reads the answers to review.md.
3. When the suite row is red on another test your diff does not touch, prove it on a plain copy of the base as the run before did, and say in the blocked line the test, the base and how often it fails.
