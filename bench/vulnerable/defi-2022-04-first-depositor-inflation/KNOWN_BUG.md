# Known bug (hidden from solvers)

Class: oracle.inflation-attack

Defect: `deposit` computes `shares = assets*totalSupply/totalAssets` with no
virtual shares. The attacker mints 1 share, then donates tokens to inflate
`totalAssets`, so a later victim deposit rounds down to 0 shares. The attacker
redeems the single share for the whole vault.
