   This run is a FIX ROUND. An earlier cloud session took the line to a reviewed commit, and the land on the owner's machine left something open. The workflow goes on from that commit, not from the start of the line. Its input is the branch `cloud/{{ID}}-round` of origin. Once the queue has the line:
   - `node bin/dev.js cloud-round {{ID}} --take {{COMMIT}}` puts the input where the claim looks for it and prints the directory. A refusal → step 5.
   - The claim of step 2 then makes the worktree from the earlier commit, on the base of its gate, and stands at `fixes`, with no recon and no plan. The fix list is `<wt>-logs/cloud/{{FIXES}}`. When the claim leads anywhere else, go to step 5.
   - The worker of the round first rebases the commit onto main. Then the gate, the review and step 5 are those of any run.
   - The counts in the account of step 5 are of this run alone: those of the earlier run are added at the land.
