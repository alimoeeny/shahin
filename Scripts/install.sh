#!/bin/bash

cd ~/prj/shahin && git switch develop && git pull && ./Scripts/package-app.sh
osascript -e 'quit app id "com.procwatch.app"'; sleep 1
rm -rf /Applications/ProcWatch.app
ditto .build/procwatch.app /Applications/ProcWatch.app && open /Applications/ProcWatch.app

