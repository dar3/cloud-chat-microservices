using Amazon.DynamoDBv2.DataModel;
using Amazon.S3;
using Amazon.S3.Transfer;
using FileService.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace FileService.Controllers
{
    [ApiController]
    [Route("api/files")]
    [Authorize] 
    public class FilesController : ControllerBase
    {
        private readonly IAmazonS3 _s3Client;
        private readonly IDynamoDBContext _dynamoDbContext;
        private readonly IConfiguration _configuration;
        private readonly string _bucketName;

        public FilesController(IAmazonS3 s3Client, IDynamoDBContext dynamoDbContext, IConfiguration configuration)
        {
            _s3Client = s3Client;
            _dynamoDbContext = dynamoDbContext;
            _configuration = configuration;
            _bucketName = _configuration["AWS:BucketName"]!;
        }

        // POST /api/files/upload
        [HttpPost("upload")]
        public async Task<IActionResult> UploadFile(IFormFile file)
        {
            if (file == null || file.Length == 0)
                return BadRequest("Nie przesłano żadnego pliku.");

            
            var username = User.Claims.FirstOrDefault(c => c.Type == "username" || c.Type == "cognito:username")?.Value;
            if (string.IsNullOrEmpty(username))
                return Unauthorized("Brak autoryzacji użytkownika.");

            var fileId = Guid.NewGuid().ToString();
            var uniqueFileName = $"{fileId}_{file.FileName}";

            try
            {
                // send file to S3
                using (var newStream = file.OpenReadStream())
                {
                    var fileTransferUtility = new TransferUtility(_s3Client);
                    await fileTransferUtility.UploadAsync(newStream, _bucketName, uniqueFileName);
                }

                // generating file URL
                var region = _configuration["AWS:Region"];
                var fileUrl = $"https://{_bucketName}.s3.{region}.amazonaws.com/{uniqueFileName}";

                // saving metadata to DynamoDB
                var metadata = new FileMetadata
                {
                    Id = fileId,
                    FileName = file.FileName,
                    Url = fileUrl,
                    UploadedBy = username,
                    Timestamp = DateTime.UtcNow
                };

                await _dynamoDbContext.SaveAsync(metadata);

                // returning response with file URL and metadata ID
                return Ok(new { originalName = file.FileName, url = fileUrl, metadataId = fileId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { Error = $"Błąd krytyczny serwera: {ex.Message}" });
            }
        }

        // GET /api/files/{id}/metadata 
        [HttpGet("{id}/metadata")]
        public async Task<IActionResult> GetFileMetadata(string id)
        {
            var metadata = await _dynamoDbContext.LoadAsync<FileMetadata>(id);
            if (metadata == null)
                return NotFound("Nie znaleziono metadanych dla podanego pliku.");

            return Ok(metadata);
        }
    }
}