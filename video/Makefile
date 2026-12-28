.PHONY: types setup check preview render demo short all clean record live
setup:
	npm ci --ignore-scripts
types:
	./node_modules/.bin/tsc
check: types
	python3 build.py
preview: check
	./node_modules/.bin/remotion studio src/index.tsx
render: types
	python3 build.py Promo
demo: types
	python3 build.py Demo
short: types
	python3 build.py Short
all: types
	python3 build.py Demo Promo Short
clean:
	rm -rf out public
record:
	bash record-live.sh
live: types
	sh render.sh LiveFrame out/LiveFrame.mp4 --overwrite
	python3 live-cut.py

.PHONY: brand guide-record guide
brand: types
	python3 build.py Brand
guide-record:
	bash record-live.sh guide
guide:
	python3 guide.py

.PHONY: guide-preview
guide-preview: types
	mkdir -p out
	sh render.sh GuideFrame out/GuidePreview.mp4 --overwrite --props='{"times":[0,3,6,9,12,15,18,21],"frames":720}'

.PHONY: guide-audio media
guide-audio:
	python3 guide_audio.py
media:
	python3 media.py
