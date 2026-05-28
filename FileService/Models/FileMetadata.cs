using Amazon.DynamoDBv2.DataModel;

namespace FileService.Models
{
    [DynamoDBTable("FileMetadata")]
    public class FileMetadata
    {
        [DynamoDBHashKey] // PK NoSQL DB
        public string Id { get; set; } = string.Empty;
        public string FileName { get; set; } = string.Empty;
        public string Url { get; set; } = string.Empty;
        public string UploadedBy { get; set; } = string.Empty;
        public DateTime Timestamp { get; set; } = DateTime.UtcNow;
    }
}