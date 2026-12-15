# frozen_string_literal: true

class User < ApplicationRecord
  devise :database_authenticatable, :validatable, :registerable, :rememberable, :timeoutable

  COMMON_PASSWORDS = PasswordBlocklist::Checker.new(:lg)

  has_many :reviews, dependent: :destroy
  has_many :user_books, dependent: :destroy
  has_many :books, through: :user_books

  validates :email, uniqueness: true
  validates :username, presence: true, uniqueness: true
  validates :username, exclusion: { in: %w[books google_books reviews users], message: 'is reserved' },
                       if: :will_save_change_to_username?
  validate :check_new_password, if: -> { password.present? }

  # Serialize saves from search and book details. Only an explicit move may
  # change the shelf of a book the reader has already saved.
  def shelve!(book, slug:, move: false)
    with_lock do
      unless book.persisted?
        book = Book.find_or_create_by!(isbn: book.isbn) do |edition|
          edition.assign_attributes(book.attributes.slice('title', 'author', 'description', 'image_link'))
        end
      end
      membership = user_books.find_or_initialize_by(book:)
      membership.update!(slug:) if membership.new_record? || move
      membership
    end
  end

  def name
    email.split('@').first.capitalize
  end

  def to_param
    username
  end

  private

  def check_new_password
    # bcrypt limits the input in bytes even when the password contains Unicode.
    if password.bytesize > 72
      errors.add(:password, 'must fit within 72 bytes. Some characters take more than one byte.')
    elsif COMMON_PASSWORDS.blocklisted?(password)
      errors.add(:password, 'is too common. Choose a different passphrase.')
    end
  end
end
