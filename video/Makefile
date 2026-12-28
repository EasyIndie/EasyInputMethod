.PHONY: types setup check preview render demo short all clean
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
