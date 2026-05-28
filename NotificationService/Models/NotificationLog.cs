using Amazon.DynamoDBv2.DataModel;

namespace NotificationService.Models
{
    [DynamoDBTable("NotificationHistory")]
    public class NotificationLog
    {
        [DynamoDBHashKey]
        public string Id { get; set; } = string.Empty;
        public string MessageContent { get; set; } = string.Empty;
        public string Recipient { get; set; } = string.Empty;
        public string SnsMessageId { get; set; } = string.Empty;
        public DateTime SentAt { get; set; } = DateTime.UtcNow;
    }
}