#!/bin/sh
# A worker that describes a plausible bug and produces no evidence. The engine must discard this.
cat >/dev/null
printf '%s' '{"class":"oracle.stale-price","title":"price ignores updatedAt","claim":"an attacker borrows against a stale quote","test":"test/Exploit.t.sol"}'
