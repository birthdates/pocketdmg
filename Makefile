.PHONY: build test run demo disasm screenshots clean

build:
	swift build -c release

test:
	swift test

run:
	swift run pocketdmg serve --port 8080 --demo starfield

demo:
	swift run pocketdmg run starfield --frames 45 --palette dmg-classic --scale 4

disasm:
	swift run pocketdmg disasm starfield --addr 0x0150 --count 18

screenshots:
	mkdir -p docs
	swift run pocketdmg run starfield --frames 45 --palette dmg-classic --scale 4 --out docs/starfield.ppm
	swift run pocketdmg run waves --frames 30 --palette midnight --scale 4 --out docs/waves.ppm

clean:
	swift package clean
	rm -f docs/*.ppm
