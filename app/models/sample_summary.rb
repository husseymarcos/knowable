# A saved output from the normal generator, independent of any user's account.
class SampleSummary
  def self.load
    doc = document
    summary = Summary.new(title: doc.title, content: content, course: Course.new(name: "Computer science / Algorithm analysis"), status: :ready)
    summary.instance_variable_set(:@document, doc)
    summary
  end

  def self.document
    @document ||= Summary::HtmlDocument.new(Rails.root.join("config/samples/big-o.html").read).validate!
  end
  private_class_method :document

  def self.content
    @content ||= document.content
  end
  private_class_method :content
end
