#!/usr/bin/env ruby
# -*- coding: utf-8 -*-
#
# CLI утилита для Enhanced PRNG
# Генерация псевдослучайных данных из семени
#
# Использование: ruby enhanced_prng_cli.rb [-s РАЗМЕР] [-seed СЕМЯ] [-length ДЛИНА] [-o ФАЙЛ]

require_relative 'enhanced_prng'
require 'optparse'

class EnhancedPRNGCLI
  def initialize
    @seed_size = 256
    @seed = nil
    @length = 1024
    @output_file = nil
  end

  def parse_args
    OptionParser.new do |opts|
      opts.banner = "Использование: #{$0} [-s РАЗМЕР] [-seed СЕМЯ] [-length ДЛИНА] [-o ФАЙЛ]"
      
      opts.on('-s', '--size РАЗМЕР', Integer, 'Размер семени в битах (256, 384, 512)') do |s|
        unless [256, 384, 512].include?(s)
          $stderr.puts "Ошибка: Неверный размер семени. Должен быть 256, 384, или 512."
          exit 1
        end
        @seed_size = s
      end
      
      opts.on('-seed', '--seed СЕМЯ', String, 'Семя (строка или путь к файлу)') do |s|
        @seed = s
      end
      
      opts.on('-l', '--length ДЛИНА', Integer, 'Длина вывода в битах (по умолчанию: 1024)') do |l|
        if l <= 0
          $stderr.puts "Ошибка: Длина должна быть положительным числом."
          exit 1
        end
        @length = l
      end
      
      opts.on('-o', '--output ФАЙЛ', String, 'Файл для вывода (по умолчанию: stdout)') do |f|
        @output_file = f
      end
      
      opts.on('-h', '--help', 'Показать эту справку') do
        puts opts
        puts "\nПримеры:"
        puts "  # Генерация из семени в файл"
        puts "  ruby #{$0} -s 256 -seed \"mysecret\" -length 8192 -o output.bin"
        puts ""
        puts "  # Генерация с stdin-семенем"
        puts "  echo \"seed\" | ruby #{$0} -s 512 -length 1024"
        puts ""
        puts "  # Генерация в hex"
        puts "  ruby #{$0} -s 256 -seed \"test\" -length 256"
        exit 0
      end
    end.parse!
  end

  def read_seed
    if @seed.nil?
      # Если семя не указано, читаем из stdin
      if $stdin.tty?
        $stderr.puts "Ошибка: Семя не указано. Используйте -seed или передайте через stdin."
        exit 1
      end
      seed_input = $stdin.read.strip
      return seed_input.bytes if seed_input.length > 0
      $stderr.puts "Ошибка: Пустое семя из stdin."
      exit 1
    end
    
    # Проверяем, является ли seed путём к файлу
    if File.exist?(@seed)
      File.binread(@seed).bytes
    else
      # Иначе используем как строку
      @seed.bytes
    end
  end

  def run
    parse_args
    
    begin
      seed_bytes = read_seed
      
      if seed_bytes.empty?
        $stderr.puts "Ошибка: Семя не может быть пустым."
        exit 1
      end
      
      # Создаём генератор
      prng = EnhancedPRNG.new(seed: seed_bytes, bits: @seed_size)
      
      # Генерируем поток
      stream = prng.generate(@length)
      
      # Выводим результат
      if @output_file
        File.binwrite(@output_file, stream.pack('C*'))
        $stderr.puts "Сгенерировано #{stream.length} байт в файл #{@output_file}"
      else
        # Выводим в hex для stdout
        puts stream.map { |b| "%02x" % b }.join
      end
      
    rescue => e
      $stderr.puts "Ошибка: #{e.message}"
      $stderr.puts e.backtrace if $DEBUG
      exit 1
    end
  end
end

if __FILE__ == $0
  EnhancedPRNGCLI.new.run
end

