require "net/http"
require "json"
require "net/http"
require "nokogiri"
require "open-uri"
require "date"
require "gemini"

class DashboardController < ApplicationController
  def index
  end

  def find
    @symbol = params[:company_symbol]
  end

  def report
      company = params[:company_symbol]
      @company = company
      sources = params[:sources] || []

    # if sources.include?("tech_crunch")
    #   # TECHCRUNCH!
    #   search_url = "https://techcrunch.com/search/#{URI.encode_www_form_component(company)}"

    #   begin
    #     html = URI.open(search_url, "User-Agent" => "Ruby/#{RUBY_VERSION}")
    #     doc = Nokogiri::HTML(html)

    #     @blogs = doc.css(".loop-card").map do |post|
    #       title_tag = post.at_css("a.loop-card__title-link")
    #       date_tag  = post.at_css("time")

    #       next unless title_tag

    #       {
    #         title: title_tag.text.strip,
    #         url: title_tag["href"],
    #         published: date_tag ? date_tag["datetime"] : "Unknown"
    #       }
    #     end.compact.first(20)

    #   rescue => e
    #     Rails.logger.error("❌ Scraping error: #{e.message}")
    #     flash.now[:alert] = "Could not fetch articles for #{company}"
    #     @blogs = []
    #   end
    # else
    # @blogs = []
    # end

    if sources.include?("google")
  # GOOGLE
  Rails.logger.info("🔍 Searching Google News RSS for: #{company}")

  # Define queries for different news categories
  queries = {
    general: company,
    mna: "#{company} mergers OR acquisitions",
    earnings: "#{company} earnings OR revenue OR quarterly results",
    leadership: "#{company} CEO OR CFO OR executive change",
    product: "#{company} product launch OR new release OR innovation",
    legal: "#{company} lawsuit OR SEC OR regulatory"
  }

  @news = {}
  Rails.logger.error("COMP: #{company}")
  begin
    queries.each do |category, query|
      rss_url = "https://news.google.com/rss/search?q=#{URI.encode_www_form_component(query)}&hl=en-US&gl=US&ceid=US:en"
      xml = URI.open(rss_url, "User-Agent" => "Ruby/#{RUBY_VERSION}")
      doc = Nokogiri::XML(xml)

      articles = doc.xpath("//item").map do |item|
        {
          title: item.at_xpath("title")&.text,
          url: item.at_xpath("link")&.text,
          published: item.at_xpath("pubDate")&.text
        }
      end

      # Sort by published date, descending
      articles = articles.sort_by { |a| Time.parse(a[:published]) rescue Time.at(0) }.reverse

      one_month_ago = Time.now - 30 * 24 * 60 * 60 # roughly 30 days ago

      articles = articles
        .select { |a| Time.parse(a[:published]) rescue nil }              # keep only articles with valid dates
        .select { |a| Time.parse(a[:published]) >= one_month_ago rescue false } # filter older than 1 month
        .sort_by { |a| Time.parse(a[:published]) }                       # sort by date
        .reverse

      # Limit the number of articles per category
      limit = case category
      when :general then 20
      when :mna then 10
      else 5
      end

      @news[category] = articles.first(limit)
      Rails.logger.info("🔍 #{category.to_s.upcase} articles found: #{doc.xpath('//item').size}")
    end

  rescue => e
    Rails.logger.error("❌ Google News RSS error: #{e.message}")
    @news = queries.keys.map { |k| [ k, [] ] }.to_h
  end
    else
      @news = []
    end

all_headers = []
    @news.each do |category, articles|
      # Add a separator for clarity in the prompt
      all_headers << "--- #{category.to_s.upcase} NEWS ---"

      articles.each do |article|
        # Only send the title (header) to save tokens and focus the model
        all_headers << article[:title]
      end
    end

    # Join all headers into a single, clean string
    news_headers_string = all_headers.join("\n")

    # Define the final prompt using interpolation
    prompt = <<~PROMPT
          System Instruction/Persona: You are a senior financial analyst providing a highly concise briefing to a major investor. Your analysis MUST be based only on the provided news article headers. Do not use external knowledge or speculation.

          Input:
          The company under review is: #{company}.
          Here are the recent news article headers:
          [START OF NEWS HEADERS]
          #{news_headers_string}
          [END OF NEWS HEADERS]

          Task: Analyze the provided news headers and summarize the current situation by identifying the primary risks and opportunities.

          Output Format (STRICTLY Follow This Structure):
          Summary: [One concise sentence summarizing the overall sentiment (positive, negative, or mixed) of the news.]
          RISKS

          [One sentence identifying a risk, followed immediately by a direct quotation of the news header that supports it in parentheses, e.g., (News Header Quote).]
          [One sentence identifying a second risk, followed immediately by a direct quotation of the news header that supports it in parentheses.]
          [One sentence identifying a third risk, followed immediately by a direct quotation of the news header that supports it in parentheses.]

          OPPORTUNITIES

          [One sentence identifying an opportunity, followed immediately by a direct quotation of the news header that supports it in parentheses.]
          [One sentence identifying a second opportunity, followed immediately by a direct quotation of the news header that supports it in parentheses.]
          [One sentence identifying a third opportunity, followed immediately by a direct quotation of the news header that supports it in parentheses.]

          Constraints:

          The entire response must be under 300 words.
          The response MUST adhere exactly to the "Output Format" structure, using the section headers, list items, and parentheses for citations.
          If fewer than three distinct risks or opportunities are available, state the available points and then write "No additional distinct points found." for the remaining required slots.
        PROMPT

    Rails.logger.info("📝 Sending prompt to Gemini for company: #{company}")
    # --- 3. GEMINI API CALL BLOCK (Moved outside the news loop) ---
    if news_headers_string.present?
      begin
        # Initialize the client (API key is auto-loaded from ENV)
        client = Gemini::Client.new

        # Call the API
        response = client.generate_content(
          prompt,
          model: "gemini-2.5-flash" # Use a fast, capable model
        )

        # Extract the generated text
        if response.valid?
          @gemini_response = response.text
        else
          @gemini_response = "Error calling Gemini API: #{response.error}"
          Rails.logger.error("❌ Gemini API Error: #{response.error}")
        end

      rescue => e
        # Handle network or client-side errors
        @gemini_response = "An error occurred during API call: #{e.message}"
        Rails.logger.error("❌ Gemini Rescue Error: #{e.message}")
      end
    else
      @gemini_response = "No recent news found for #{company} to generate an analysis."
    end
  end
  def google_search
    company = params[:company_symbol]
    source = params[:sources]
    redirect_to report_path(company_symbol: company, sources: source)
  end
end
