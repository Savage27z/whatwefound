#!/bin/sh
# A worker that tried and failed. It says so instead of claiming something.
cat >/dev/null
printf '%s' '{"class":"oracle.cross-market-price","refuted":"the market reads one feed and both legs use the same price, so cross-market drift is unobservable here","method":"read price() and collateralValue(); both call the same feed; grepped for a second oracle and found none"}'
