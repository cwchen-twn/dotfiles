# A hint and the check it depends on are tied both ways

A message that advises a command another component checks ("To use it: `cdisk format X`") follows that check, not a
copy of it. Where the message's code can't import the check, it takes the check as a callback whose zero value shows
no hint. A test ties the two over every fixture in both directions: a hint wherever the check accepts, and none
wherever it refuses. A one-way test passes when every hint is gone. In cwchen-twn/catopia-disk#21 the first test
checked only "no hint where format refuses"; removing all hints (a mutation) passed it, while the two-way test fails
on 6 disks.
