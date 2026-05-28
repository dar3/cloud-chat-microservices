using ChatService.Data;
using ChatService.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace ChatService.Controllers
{
    [ApiController]
    [Route("api/messages")]
    [Authorize]
    public class MessagesController : ControllerBase
    {
        private readonly ChatDbContext _context;

        public MessagesController(ChatDbContext context)
        {
            _context = context;
        }

        [HttpGet]
        public async Task<IActionResult> GetMessages()
        {
            var messages = await _context.ChatMessages
                                         .OrderBy(m => m.Timestamp)
                                         .ToListAsync();
            return Ok(messages);
        }

        [HttpPost]
        public async Task<IActionResult> SendMessage([FromBody] ChatMessage message)
        {
            // Extracting the username from the JWT token claims
            var username = User.Claims.FirstOrDefault(c => c.Type == "username" || c.Type == "cognito:username")?.Value;

            if (string.IsNullOrEmpty(username))
                return Unauthorized("Brak nazwy użytkownika w tokenie.");

            message.Username = username;
            message.Timestamp = DateTime.UtcNow;

            _context.ChatMessages.Add(message);
            await _context.SaveChangesAsync();

            return Ok(message);
        }
    }
}