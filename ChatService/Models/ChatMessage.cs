namespace ChatService.Models
{
    public class ChatMessage
    {
        public int Id { get; set; }
        public string Username { get; set; } = string.Empty;
        public string? Content { get; set; }
        public bool IsFile { get; set; }
        public string? FileUrl { get; set; }
        public DateTime Timestamp { get; set; } = DateTime.UtcNow;
    }
}