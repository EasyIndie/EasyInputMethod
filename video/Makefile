.PHONY: setup check preview render demo short all clean
setup:
	npm ci --ignore-scripts
check:
	./node_modules/.bin/tsc
	python3 build.py
preview: check
	./node_modules/.bin/remotion studio src/index.tsx
render: check
	python3 build.py Promo
demo: check
	python3 build.py Demo
short: check
	python3 build.py Short
all: check
	python3 build.py Demo Promo Short
clean:
	rm -rf out public
