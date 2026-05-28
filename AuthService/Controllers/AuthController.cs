using Amazon.CognitoIdentityProvider;
using Amazon.CognitoIdentityProvider.Model;
using AuthService.Models;
using Microsoft.AspNetCore.Mvc;

namespace AuthService.Controllers
{
    [ApiController]
    [Route("api/auth")]
    public class AuthController : ControllerBase
    {
        private readonly IAmazonCognitoIdentityProvider _cognitoClient;
        private readonly IConfiguration _configuration;
        private readonly string _clientId;

        
        public AuthController(IAmazonCognitoIdentityProvider cognitoClient, IConfiguration configuration)
        {
            _cognitoClient = cognitoClient;
            _configuration = configuration;
            _clientId = _configuration["Cognito:ClientId"];
        }

        [HttpPost("register")]
        public async Task<IActionResult> Register([FromBody] RegisterDto request)
        {
            try
            {
               
                var signUpRequest = new SignUpRequest
                {
                    ClientId = _clientId,
                    Username = request.Username,
                    Password = request.Password,
                    UserAttributes = new List<AttributeType>
            {
                new AttributeType { Name = "email", Value = request.Email }
            }
                };

                await _cognitoClient.SignUpAsync(signUpRequest);

             
                var userPoolId = _configuration["Cognito:UserPoolId"];

                var confirmRequest = new AdminConfirmSignUpRequest
                {
                    UserPoolId = userPoolId,
                    Username = request.Username
                };

                await _cognitoClient.AdminConfirmSignUpAsync(confirmRequest);

                return Ok(new { Message = "Rejestracja zakończona sukcesem. Konto zostało automatycznie aktywowane." });
            }
            catch (Exception ex)
            {
                return BadRequest(new { Error = ex.Message });
            }
        }

        [HttpPost("login")]
        public async Task<IActionResult> Login([FromBody] LoginDto request)
        {
            try
            {
                var authRequest = new InitiateAuthRequest
                {
                    ClientId = _clientId,
                    AuthFlow = AuthFlowType.USER_PASSWORD_AUTH,
                    AuthParameters = new Dictionary<string, string>
                    {
                        { "USERNAME", request.Username },
                        { "PASSWORD", request.Password }
                    }
                };

                var response = await _cognitoClient.InitiateAuthAsync(authRequest);

                
                return Ok(new
                {
                    AccessToken = response.AuthenticationResult.AccessToken,
                    IdToken = response.AuthenticationResult.IdToken
                });
            }
            catch (Exception ex)
            {
                return Unauthorized(new { Error = ex.Message });
            }
        }
    }
}