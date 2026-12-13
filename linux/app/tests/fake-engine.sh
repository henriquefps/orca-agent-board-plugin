#!/bin/sh
# A stand-in engine for tst_bridge: says hello, sends one state, then dies (exit 3) so the app restarts it.
echo '{"type":"hello","protocol":1,"engine":"fake"}'
echo '{"type":"state","full":true,"seq":1,"tray":{"count":1}}'
sleep 0.2
exit 3
