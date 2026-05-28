using Amazon.DynamoDBv2.DataModel;
using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using NotificationService.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace NotificationService.Controllers
{
    [ApiController]
    [Route("api/notifications")]
    [Authorize] 
    public class NotificationsController : ControllerBase
    {
        private readonly IAmazonSimpleNotificationService _snsClient;
        private readonly IDynamoDBContext _dynamoDbContext;
        private readonly IConfiguration _configuration;
        private readonly string _topicArn;

        public NotificationsController(IAmazonSimpleNotificationService snsClient, IDynamoDBContext dynamoDbContext, IConfiguration configuration)
        {
            _snsClient = snsClient;
            _dynamoDbContext = dynamoDbContext;
            _configuration = configuration;
            _topicArn = _configuration["AWS:TopicArn"]!;
        }

        // POST /api/notifications
        [HttpPost]
        public async Task<IActionResult> SendNotification([FromBody] NotificationRequestDto dto)
        {
            var username = User.Claims.FirstOrDefault(c => c.Type == "username" || c.Type == "cognito:username")?.Value ?? "System";

            try
            {
                // AWS SNS
                var publishRequest = new PublishRequest
                {
                    TopicArn = _topicArn,
                    Message = $"Nowa wiadomość od {username}: {dto.MessageContent}",
                    Subject = "Powiadomienie z aplikacji ChatApp"
                };

                var publishResponse = await _snsClient.PublishAsync(publishRequest);

                // Saving chat history to DynamoDB
                var log = new NotificationLog
                {
                    Id = Guid.NewGuid().ToString(),
                    MessageContent = dto.MessageContent,
                    Recipient = "All SNS subscribers",
                    SnsMessageId = publishResponse.MessageId,
                    SentAt = DateTime.UtcNow
                };

                await _dynamoDbContext.SaveAsync(log);

                return Ok(new { Message = "Powiadomienie wysłane pomyślnie!", SnsMessageId = publishResponse.MessageId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { Error = $"Błąd modułu powiadomień: {ex.Message}" });
            }
        }

        // GET /api/notifications
        [HttpGet]
        public async Task<IActionResult> GetNotificationHistory()
        {
          
            var conditions = new List<ScanCondition>();
            var history = await _dynamoDbContext.ScanAsync<NotificationLog>(conditions).GetRemainingAsync();

            return Ok(history.OrderByDescending(h => h.SentAt));
        }
    }
}