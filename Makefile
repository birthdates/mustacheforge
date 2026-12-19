.PHONY: test bench serve help

help:
	@echo "MustacheForge commands:"
	@echo "  make test   - Run the full Minitest suite"
	@echo "  make bench  - Run the rendering benchmark"
	@echo "  make serve  - Start the interactive Web Studio (http://127.0.0.1:4567)"

test:
	ruby -Ilib:test -e 'Dir["test/*_test.rb"].sort.each { |f| require File.expand_path(f) }'

bench:
	ruby bin/mustacheforge bench 2000

serve:
	ruby bin/mustacheforge serve
