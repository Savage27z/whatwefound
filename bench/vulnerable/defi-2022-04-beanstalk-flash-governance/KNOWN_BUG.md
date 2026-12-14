# Known bug (hidden from solvers)

Class: flashloan.governance

Defect: `vote` counts `gov.balanceOf(msg.sender)` at vote time and `execute`
has no timelock. One transaction can flash-borrow the tokens, propose a
treasury transfer, vote, and execute before repaying.
