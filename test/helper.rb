begin
  require 'simplecov'
  SimpleCov.start do
    add_filter '/test/'
  end
rescue LoadError
  # simplecov is optional when running tests directly with stdlib minitest
end

require 'minitest/autorun'

Dir[File.dirname(__FILE__) + '/fixtures/*.rb'].each do |f|
  require f
end
