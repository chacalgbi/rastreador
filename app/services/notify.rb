require 'net/http'
require 'uri'
require 'json'
require 'cgi'

class Notify
  WHATSAPP_LOCAL_URL = "http://localhost:8094/alertaWhatsApp".freeze
  WHATSAPP_MUTEX = Mutex.new
  @whatsapp_counter = 0

  def self.email(email, titulo, corpo)
    NotifyMailer.notify(email, titulo, corpo).deliver_later
    log("email ENQUEUED | Enfileirado para #{email}")
    { "erroGeral" => "nao", "msg" => "Email enviado com sucesso" }
  rescue StandardError => e
    msg = "email ERRO | To: #{email}, Title: #{titulo}, Body: #{corpo}, Exception: #{e.message} | #<#{e.backtrace.first(6).join("\n")}>"
    log(msg)
    SaveLog.new('notify_error', "Notify.#{msg}").save
    { "erroGeral" => "sim", "msg" => "Erro ao enviar email: #{e.message}" }
  end

  def self.telegram(chat_id, corpo)
    begin
      encoded_text = CGI.escape(corpo)
      url = "https://api.telegram.org/bot#{ENV["TOKEN_BOT"]}/sendMessage?chat_id=#{chat_id}&text=#{encoded_text}"

      log("telegram | URL: #{url}")

      response = Net::HTTP.get_response(URI(url))
      resp = JSON.parse(response.body)

      if response.is_a?(Net::HTTPSuccess)
        log("telegram SUCCESS | Enviado para #{resp.dig('result', 'chat', 'username')}")
      else
        log_msg = "telegram ERRO | Chat_id: #{chat_id}, Msg: #{corpo}, Response_code: #{response.code}, Response_body: #{resp}"
        log(log_msg)
        SaveLog.new('notify_error', "Notify.#{log_msg}").save
      end

      resp
    rescue StandardError => e
      log("telegram ERRO | Exception: #{e.message}")
      SaveLog.new('notify_error', "Notify.telegram | Exception: #{e.message}").save
      false
    end
  end

  def self.whatsapp(cel_number, corpo)
    # Alterna o envio entre o serviço remoto (whatsapp1) e o local (whatsapp2).
    # Se o escolhido falhar, tenta o outro.
    use_first = WHATSAPP_MUTEX.synchronize { (@whatsapp_counter += 1).odd? }
    primary, secondary = use_first ? [:whatsapp1, :whatsapp2] : [:whatsapp2, :whatsapp1]

    result = public_send(primary, cel_number, corpo)
    return result if whatsapp_ok?(result)

    log("whatsapp FALLBACK | #{primary} falhou, tentando #{secondary}")
    public_send(secondary, cel_number, corpo)
  end

  def self.whatsapp_ok?(result)
    result.is_a?(Hash) && result["erroGeral"] == "nao"
  end

  def self.whatsapp1(cel_number, corpo)
    payload = {
      identidade: "Notify.whatsapp1 #{cel_number}",
      userAdmin: ENV["NOTIFY_USER"],
      passAdmin: ENV["NOTIFY_PASS"],
      cel: cel_number.gsub(/\D/, ''),
      msg: corpo
    }

    send_whatsapp("whatsapp1", ENV["NOTIFY_WHATSAPP"], payload, cel_number)
  end

  def self.whatsapp2(cel_number, corpo)
    payload = {
      cel: cel_number.gsub(/\D/, ''),
      msg: corpo
    }

    send_whatsapp("whatsapp2", WHATSAPP_LOCAL_URL, payload, cel_number)
  end

  def self.send_whatsapp(name, url, payload, cel_number)
    log("#{name} | Payload: #{payload.except(:passAdmin)}")

    uri = URI(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 10
    http.read_timeout = 60
    http.write_timeout = 60
    request = Net::HTTP::Post.new(uri.path, { 'Content-Type' => 'application/json' })
    request.body = payload.to_json
    response = http.request(request)
    data = JSON.parse(response.body)

    if response.is_a?(Net::HTTPSuccess)
      log("#{name} SUCCESS | Enviado para #{cel_number}")
    else
      log_msg = "#{name} ERRO | Payload: #{payload.except(:passAdmin)}, Response_code: #{response.code}, Response_body: #{data}"
      log(log_msg)
      SaveLog.new('notify_error', "Notify.#{log_msg}").save
    end

    data
  rescue StandardError => e
    log("#{name} ERRO | Exception: #{e.message}")
    SaveLog.new('notify_error', "Notify.#{name} | Exception: #{e.message}").save
    false
  end

  private

  def self.log(message)
    msg = "Notify.#{message}"
    Rails.logger.info(msg)
  end
end
