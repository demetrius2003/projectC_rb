#!/usr/bin/env ruby
# -*- coding: utf-8 -*-
#
# Enhanced PRNG - Улучшенный псевдослучайный генератор на основе семени
# Современный криптографически стойкий псевдослучайный генератор (CSPRNG)
# Использует Counter Mode с функциями P и Q для генерации потока

require_relative 'enhanced_hash'

module EnhancedPRNGCore
  include EnhancedHash
  extend self

  class Context
    attr_accessor :state, :nbytes, :seed_nbits, :columns, :rounds, :initial_seed

    def initialize(seed_nbits)
      @seed_nbits = seed_nbits
      if seed_nbits <= 256
        @rounds = EnhancedHash::NR_512
        @columns = EnhancedHash::NB_512
        @nbytes = EnhancedHash::STATE_BYTE_SIZE_512
      elsif seed_nbits <= 384
        @rounds = EnhancedHash::NR_512
        @columns = EnhancedHash::NB_512
        @nbytes = EnhancedHash::STATE_BYTE_SIZE_512
      else
        @rounds = EnhancedHash::NR_1024
        @columns = EnhancedHash::NB_1024
        @nbytes = EnhancedHash::STATE_BYTE_SIZE_1024
      end
      @state = Array.new(@columns) { Array.new(EnhancedHash::ROWS, 0) }
      @initial_seed = nil
    end
  end

  # Производное состояние из семени
  # Заполняет состояние из семени, используя расширение и перемешивание
  def derive_state_from_seed(seed_bytes, seed_nbits)
    ctx = Context.new(seed_nbits)
    
    # Нормализуем seed_bytes до нужного размера
    seed_size_bytes = seed_nbits / EnhancedHash::BITS_IN_BYTE
    normalized_seed = seed_bytes.dup
    
    # Если семя короче, расширяем его через повторение с вариацией
    if normalized_seed.length < seed_size_bytes
      original_length = normalized_seed.length
      (seed_size_bytes - original_length).times do |i|
        # Расширение через XOR и циклический сдвиг
        idx = i % original_length
        val = normalized_seed[idx]
        val = ((val << 1) | (val >> 7)) & 0xFF
        val ^= (i & 0xFF)
        normalized_seed << val
      end
    elsif normalized_seed.length > seed_size_bytes
      # Если длиннее, усекаем
      normalized_seed = normalized_seed[0...seed_size_bytes]
    end
    
    # Заполняем состояние из семени
    byte_idx = 0
    (0...ctx.columns).each do |col|
      (0...EnhancedHash::ROWS).each do |row|
        if byte_idx < normalized_seed.length
          ctx.state[col][row] = normalized_seed[byte_idx] & 0xFF
        else
          # Если семя закончилось, заполняем через расширение
          prev_idx = (byte_idx - normalized_seed.length) % normalized_seed.length
          ctx.state[col][row] = (normalized_seed[prev_idx] ^ (byte_idx & 0xFF)) & 0xFF
        end
        byte_idx += 1
      end
    end
    
    # Дополнительное перемешивание состояния для лучшей диффузии
    mix_seed = normalized_seed.each_with_index.inject(0) { |acc, (b, idx)| acc ^ (b << ((idx % 8) * 8)) }
    (0...ctx.columns).each do |col|
      (0...EnhancedHash::ROWS).each do |row|
        mix_val = ((mix_seed >> ((col * EnhancedHash::ROWS + row) % 32)) & 0xFF)
        ctx.state[col][row] = (ctx.state[col][row] ^ mix_val) & 0xFF
      end
    end
    
    # Извлекаем initial_seed для генерации компонентов
    seed = 0
    (0...[EnhancedHash::ROWS, ctx.columns].min).each do |i|
      seed |= (ctx.state[0][i] << (i * 8))
    end
    ctx.initial_seed = seed
    
    ctx
  end

  # Преобразование счётчика в блок состояния
  def counter_to_block(counter, columns)
    block = Array.new(columns) { Array.new(EnhancedHash::ROWS, 0) }
    
    # Преобразуем счётчик в байты (little-endian)
    counter_bytes = []
    8.times do |i|
      counter_bytes << ((counter >> (i * 8)) & 0xFF)
    end
    
    # Заполняем блок из счётчика
    byte_idx = 0
    (0...columns).each do |col|
      (0...EnhancedHash::ROWS).each do |row|
        if byte_idx < counter_bytes.length
          block[col][row] = counter_bytes[byte_idx]
        else
          # Если счётчик закончился, заполняем через расширение
          block[col][row] = (counter_bytes[byte_idx % counter_bytes.length] ^ (byte_idx & 0xFF)) & 0xFF
        end
        byte_idx += 1
      end
    end
    
    # Добавляем вариацию на основе позиции колонки
    (0...columns).each do |col|
      (0...EnhancedHash::ROWS).each do |row|
        block[col][row] = (block[col][row] ^ ((col * EnhancedHash::ROWS + row) & 0xFF)) & 0xFF
      end
    end
    
    block
  end

  # XOR двух блоков состояния
  def xor_state_blocks(state1, state2, columns)
    result = Array.new(columns) { Array.new(EnhancedHash::ROWS, 0) }
    (0...columns).each do |col|
      (0...EnhancedHash::ROWS).each do |row|
        result[col][row] = (state1[col][row] ^ state2[col][row]) & 0xFF
      end
    end
    result
  end

  # Копирование блока состояния
  def copy_state_block(state, columns)
    Array.new(columns) { |col| Array.new(EnhancedHash::ROWS) { |row| state[col][row] } }
  end

  # Преобразование блока состояния в байтовый массив
  def state_block_to_bytes(state, columns)
    bytes = []
    (0...EnhancedHash::ROWS).each do |row|
      (0...columns).each do |col|
        bytes << state[col][row]
      end
    end
    bytes
  end

  # Генерация потока псевдослучайных данных
  def generate(ctx, length_bits)
    length_bytes = (length_bits + EnhancedHash::BITS_IN_BYTE - 1) / EnhancedHash::BITS_IN_BYTE
    needed_blocks = (length_bytes + ctx.nbytes - 1) / ctx.nbytes
    
    stream = []
    
    # Генерация блоков в Counter Mode
    needed_blocks.times do |counter|
      # Преобразуем счётчик в блок
      counter_block = counter_to_block(counter, ctx.columns)
      
      # temp1 = state XOR counter_block
      temp1 = xor_state_blocks(ctx.state, counter_block, ctx.columns)
      
      # temp2 = counter_block (копия)
      temp2 = copy_state_block(counter_block, ctx.columns)
      
      # Применяем P и Q функции
      EnhancedHash.p_function(ctx, temp1)
      EnhancedHash.q_function(ctx, temp2)
      
      # output_block = temp1 XOR temp2
      output_block = xor_state_blocks(temp1, temp2, ctx.columns)
      
      # Преобразуем в байты и добавляем в поток
      block_bytes = state_block_to_bytes(output_block, ctx.columns)
      stream.concat(block_bytes)
      
      # Обновление состояния для следующего блока
      ctx.state = xor_state_blocks(ctx.state, output_block, ctx.columns)
    end
    
    # Output Transformation (финальное преобразование)
    temp = copy_state_block(ctx.state, ctx.columns)
    EnhancedHash.p_function(ctx, temp)
    
    # Финальное перемешивание потока
    stream_bytes = stream[0...length_bytes]
    temp_bytes = state_block_to_bytes(temp, ctx.columns)
    
    (0...stream_bytes.length).each do |i|
      stream_bytes[i] = (stream_bytes[i] ^ temp_bytes[i % temp_bytes.length]) & 0xFF
    end
    
    # Усечение до нужной длины
    stream_bytes[0...length_bytes]
  end

  # Основной класс для использования
  class Generator
    def initialize(seed:, bits: 256)
      @seed = seed
      @bits = bits
      
      # Преобразуем seed в байты
      seed_bytes = if seed.is_a?(String)
        seed.bytes
      elsif seed.is_a?(Array)
        seed
      else
        seed.to_s.bytes
      end
      
      # Создаём контекст и инициализируем состояние
      @ctx = EnhancedPRNGCore.derive_state_from_seed(seed_bytes, bits)
    end

    def generate(length_bits)
      EnhancedPRNGCore.generate(@ctx, length_bits)
    end

    def generate_hex(length_bits)
      generate(length_bits).map { |b| "%02x" % b }.join
    end

    def generate_string(length_bits)
      generate(length_bits).pack('C*')
    end
  end
end

# Основной класс для удобного использования (обёртка)
class EnhancedPRNG
  def initialize(seed:, bits: 256)
    @generator = EnhancedPRNGCore::Generator.new(seed: seed, bits: bits)
  end

  def generate(length_bits)
    @generator.generate(length_bits)
  end

  def to_hex
    # Для обратной совместимости, если нужно
    raise "Use generate_hex(length_bits) instead"
  end

  def generate_hex(length_bits)
    @generator.generate_hex(length_bits)
  end

  def generate_string(length_bits)
    @generator.generate_string(length_bits)
  end
end

